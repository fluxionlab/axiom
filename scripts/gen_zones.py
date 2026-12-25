#!/usr/bin/env python3
"""Writes src/internal/calendar/zones.mbt from a compiled copy of the IANA time zone database.

    python3 -I scripts/gen_zones.py /usr/share/zoneinfo src/internal/calendar/zones.mbt
    moon fmt

The directory holds one compiled file (TZif, RFC 9636) for each zone, and `tzdata.zi`, the source it
was compiled from, which tells the version and which names are only other names for a zone. The
database is in the public domain.

Everything the files tell is kept: every change of the offset there ever was, and the rule by which
it goes on after the last one that is written out. A change the rule gives as well is left out.
What is written is read back and compared before the file is made.
"""

import datetime
import hashlib
import os
import re
import struct
import sys

# Not zones: a copy of one, and what is not a file of this kind.
SKIPPED = {"posixrules", "localtime", "posix", "right"}
DAY = 86400
BIAS = 1 << 35


def read(path):
    """The offset at first, the changes (second, offset from then on), the rule at the end."""
    data = open(path, "rb").read()
    if data[:4] != b"TZif":
        return None
    assert data[4:5] >= b"2", path

    def counts(at):
        return struct.unpack(">6l", data[at + 20 : at + 44])

    isut, isstd, leap, times, types, chars = counts(0)
    at = 44 + times * 5 + types * 6 + chars + leap * 8 + isstd + isut
    isut, isstd, leap, times, types, chars = counts(at)
    assert leap == 0, f"{path} counts leap seconds"
    at += 44
    seconds = struct.unpack(f">{times}q", data[at : at + 8 * times])
    at += 8 * times
    which = data[at : at + times]
    at += times
    offsets = [struct.unpack(">lbB", data[at + 6 * i : at + 6 * i + 6])[0] for i in range(types)]
    at += 6 * types + chars + isstd + isut
    rule = data[at:].strip(b"\n").decode()
    first = now = offsets[0]
    changes = []
    for second, i in zip(seconds, which):
        if offsets[i] != now:
            now = offsets[i]
            changes.append((second, now))
    return first, changes, rule


def clock(text):
    sign = -1 if text.startswith("-") else 1
    parts = [int(x) for x in text.lstrip("+-").split(":")] + [0, 0]
    return sign * (parts[0] * 3600 + parts[1] * 60 + parts[2])


def tail_of(rule):
    """(standard, summer, start, end), a day as (month, week, weekday, second); None where nothing changes."""
    name = r"(?:<[^>]+>|[A-Za-z]{3,})"
    m = re.fullmatch(rf"{name}([-+\d:]+)(?:{name}([-+\d:]+)?,([^,]+),([^,]+))?", rule)
    assert m, rule
    standard = -clock(m[1])
    if m[3] is None:
        return standard, None
    summer = -clock(m[2]) if m[2] else standard + 3600

    def day(text):
        d = re.fullmatch(r"M(\d+)\.(\d)\.(\d)(?:/(.+))?", text)
        assert d, rule
        return int(d[1]), int(d[2]), int(d[3]), clock(d[4]) if d[4] else 7200

    return standard, (summer, day(m[3]), day(m[4]))


def of_year(year, day):
    """The day as days since 1970 times the seconds of one, and the second in it."""
    month, week, weekday, second = day
    first = datetime.date(year, month, 1)
    d = first + datetime.timedelta((weekday - first.isoweekday()) % 7 + 7 * (week - 1))
    if d.month != month:
        d -= datetime.timedelta(7)
    return (d - datetime.date(1970, 1, 1)).days * DAY + second


def by_rule(tail, years):
    standard, summer = tail
    if summer is None:
        return []
    offset, start, end = summer
    out = []
    for year in years:
        out.append((of_year(year, start) - standard, offset))
        out.append((of_year(year, end) - offset, standard))
    return sorted(out)


def trimmed(name, first, changes, tail):
    """Without the changes at the end that the rule gives as well."""
    if tail[1] is None:
        assert (changes[-1][1] if changes else first) == tail[0], name
        return changes
    ruled = by_rule(tail, range(1900, 2101))
    last = changes[-1][0]
    keep = len(changes)
    while keep > 1:
        from_ = changes[keep - 2][0]
        if changes[keep - 1 :] != [x for x in ruled if from_ < x[0] <= last]:
            break
        keep -= 1
    return changes[:keep]


def digit(n):
    # 64 characters in a row from `0`, but for the backslash.
    c = 0x30 + n
    return chr(c + 1 if c >= 0x5C else c)


def undigit(c):
    return ord(c) - (0x31 if c > "\\" else 0x30)


def written(changes, offsets):
    out = []
    for second, offset in changes:
        n = second + BIAS
        assert 0 <= n < 1 << 36
        out += [digit(n >> shift & 63) for shift in (30, 24, 18, 12, 6, 0)]
        out.append(digit(offsets.index(offset)))
    return "".join(out)


def read_back(text, offsets):
    out = []
    for i in range(0, len(text), 7):
        n = 0
        for c in text[i : i + 6]:
            n = n << 6 | undigit(c)
        out.append((n - BIAS, offsets[undigit(text[i + 6])]))
    return out


def main(source, target):
    zi = open(os.path.join(source, "tzdata.zi")).read()
    version = re.match(r"# version (\d{4}[a-z]+)", zi)[1]
    links = {name: to for to, name in re.findall(r"^L (\S+) (\S+)$", zi, re.M)}
    found = {}
    for where, dirs, files in os.walk(source):
        dirs[:] = [d for d in dirs if d not in SKIPPED]
        for file in files:
            path = os.path.join(where, file)
            name = os.path.relpath(path, source)
            zone = None if name in SKIPPED else read(path)
            if zone:
                found[name] = zone
    links = {name: to for name, to in links.items() if name in found}
    for name in links:
        # One that points at another one points where that one does.
        while links[name] in links:
            links[name] = links[links[name]]
        assert found[name] == found[links[name]], name

    digest = hashlib.sha256()
    zones = []
    for name in sorted(set(found) - set(links)):
        first, changes, rule = found[name]
        digest.update(repr((name, first, changes, rule)).encode())
        tail = tail_of(rule)
        kept = trimmed(name, first, changes, tail)
        offsets = [first]
        for _, offset in kept:
            if offset not in offsets:
                offsets.append(offset)
        text = written(kept, offsets)
        assert read_back(text, offsets) == kept, name
        if tail[1]:
            last = kept[-1][0]
            on = [x for x in by_rule(tail, range(1900, 2101)) if last < x[0] <= changes[-1][0]]
            assert kept + on == changes, name
            offset, start, end = tail[1]
            day = lambda d: "{ month: %d, week: %d, weekday: %d, second: %d }" % d
            tail_text = f"Some({{ standard: {tail[0]}, summer: {offset}, start: {day(start)}, end: {day(end)} }})"
        else:
            tail_text = "None"
        zones.append(
            f'  "{name}": {{ offsets: {offsets}, changes: "{text}", rule: {tail_text} }},'
        )
    digest.update(repr(sorted(links.items())).encode())

    with open(target, "w") as out:
        out.write(
            f"""// Made by scripts/gen_zones.py from the IANA time zone database, which is in the public domain. Not to
// be changed by hand.
//
// Version {version}, {len(zones)} zones and {len(links)} other names of them.
// SHA-256 of what was read: {digest.hexdigest()}

///|
/// Which version of the database it is.
pub let version : String = "{version}"

///|
/// By its name: every change of the offset that is written out, and how it goes on after the last.
let zones : Map[String, Zone] = {{
"""
        )
        out.write("\n".join(zones))
        out.write("\n}\n\n///|\n/// Other names, most of them old, and the zone each is.\nlet links : Map[String, String] = {\n")
        out.write("\n".join(f'  "{name}": "{links[name]}",' for name in sorted(links)))
        out.write("\n}\n")
    print(version, len(zones), "zones", len(links), "links", sum(len(z) for z in zones), "characters")


if __name__ == "__main__":
    main(*sys.argv[1:])
