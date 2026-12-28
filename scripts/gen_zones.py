#!/usr/bin/env python3
"""Generates src/internal/calendar/zones.mbt from a compiled IANA TZif v2 directory.

Usage:
    python3 -I scripts/gen_zones.py /usr/share/zoneinfo src/internal/calendar/zones.mbt
    moon fmt

Reads compiled TZif v2+ files (RFC 9636) and `tzdata.zi` (version & link aliases),
preserves all historical transitions plus the POSIX tail rule (trimming only
redundant tail transitions already implied by the rule), and round-trip verifies
every encoded zone before writing the MoonBit source file.
"""

import datetime
import hashlib
import os
import re
import struct
import sys

SKIPPED = {"posixrules", "localtime", "posix", "right"}
SECONDS_PER_DAY = 86400
TRANSITION_BIAS = 1 << 35


def read_tzif(path):
    """Returns (initial_offset, transitions[(utc_sec, offset)], posix_rule) or None."""
    data = open(path, "rb").read()
    if data[:4] != b"TZif":
        return None
    assert data[4:5] >= b"2", path

    def read_counts(at):
        return struct.unpack(">6l", data[at + 20 : at + 44])

    isut, isstd, leap, times, types, chars = read_counts(0)
    at = 44 + times * 5 + types * 6 + chars + leap * 8 + isstd + isut
    isut, isstd, leap, times, types, chars = read_counts(at)
    assert leap == 0, f"{path} contains leap seconds"
    at += 44
    seconds = struct.unpack(f">{times}q", data[at : at + 8 * times])
    at += 8 * times
    type_indices = data[at : at + times]
    at += times
    offsets = [
        struct.unpack(">lbB", data[at + 6 * i : at + 6 * i + 6])[0]
        for i in range(types)
    ]
    at += 6 * types + chars + isstd + isut
    rule = data[at:].strip(b"\n").decode()
    first = current = offsets[0]
    transitions = []
    for second, idx in zip(seconds, type_indices):
        if offsets[idx] != current:
            current = offsets[idx]
            transitions.append((second, current))
    return first, transitions, rule


def parse_clock_offset(text):
    sign = -1 if text.startswith("-") else 1
    parts = [int(x) for x in text.lstrip("+-").split(":")] + [0, 0]
    return sign * (parts[0] * 3600 + parts[1] * 60 + parts[2])


def parse_posix_rule(rule):
    """Parses POSIX TZ tail into (standard_offset, (daylight_offset, start, end) | None)."""
    tz_abbr = r"(?:<[^>]+>|[A-Za-z]{3,})"
    m = re.fullmatch(
        rf"{tz_abbr}([-+\d:]+)(?:{tz_abbr}([-+\d:]+)?,([^,]+),([^,]+))?", rule
    )
    assert m, rule
    standard = -parse_clock_offset(m[1])
    if m[3] is None:
        return standard, None
    daylight = -parse_clock_offset(m[2]) if m[2] else standard + 3600

    def parse_m_date(text):
        d = re.fullmatch(r"M(\d+)\.(\d)\.(\d)(?:/(.+))?", text)
        assert d, rule
        return int(d[1]), int(d[2]), int(d[3]), parse_clock_offset(d[4]) if d[4] else 7200

    return standard, (daylight, parse_m_date(m[3]), parse_m_date(m[4]))


def rule_date_local_second(year, day_spec):
    month, week, weekday, second = day_spec
    first = datetime.date(year, month, 1)
    d = first + datetime.timedelta((weekday - first.isoweekday()) % 7 + 7 * (week - 1))
    if d.month != month:
        d -= datetime.timedelta(7)
    return (d - datetime.date(1970, 1, 1)).days * SECONDS_PER_DAY + second


def expand_rule_transitions(tail, years):
    standard, dst = tail
    if dst is None:
        return []
    daylight, start, end = dst
    out = []
    for year in years:
        out.append((rule_date_local_second(year, start) - standard, daylight))
        out.append((rule_date_local_second(year, end) - daylight, standard))
    return sorted(out)


def trim_redundant_tail(name, first, transitions, tail):
    """Strips trailing explicit transitions already generated identically by the POSIX rule."""
    if tail[1] is None:
        assert (transitions[-1][1] if transitions else first) == tail[0], name
        return transitions
    ruled = expand_rule_transitions(tail, range(1900, 2101))
    last = transitions[-1][0]
    keep = len(transitions)
    while keep > 1:
        from_sec = transitions[keep - 2][0]
        if transitions[keep - 1 :] != [x for x in ruled if from_sec < x[0] <= last]:
            break
        keep -= 1
    return transitions[:keep]


def encode_digit(n):
    c = 0x30 + n
    return chr(c + 1 if c >= 0x5C else c)


def decode_digit(c):
    return ord(c) - (0x31 if c > "\\" else 0x30)


def encode_transitions(transitions, offsets):
    out = []
    for second, offset in transitions:
        n = second + TRANSITION_BIAS
        assert 0 <= n < 1 << 36
        out += [encode_digit((n >> shift) & 63) for shift in (30, 24, 18, 12, 6, 0)]
        out.append(encode_digit(offsets.index(offset)))
    return "".join(out)


def decode_transitions(text, offsets):
    out = []
    for i in range(0, len(text), 7):
        n = 0
        for c in text[i : i + 6]:
            n = (n << 6) | decode_digit(c)
        out.append((n - TRANSITION_BIAS, offsets[decode_digit(text[i + 6])]))
    return out


def main(source, target):
    zi = open(os.path.join(source, "tzdata.zi")).read()
    version = re.match(r"# version (\d{4}[a-z]+)", zi)[1]
    aliases = {alias: canonical for canonical, alias in re.findall(r"^L (\S+) (\S+)$", zi, re.M)}
    found = {}
    for where, dirs, files in os.walk(source):
        dirs[:] = [d for d in dirs if d not in SKIPPED]
        for filename in files:
            path = os.path.join(where, filename)
            name = os.path.relpath(path, source)
            zone = None if name in SKIPPED else read_tzif(path)
            if zone:
                found[name] = zone
    aliases = {alias: canonical for alias, canonical in aliases.items() if alias in found}
    for alias in aliases:
        while aliases[alias] in aliases:
            aliases[alias] = aliases[aliases[alias]]
        assert found[alias] == found[aliases[alias]], alias

    digest = hashlib.sha256()
    zone_entries = []
    for name in sorted(set(found) - set(aliases)):
        first, transitions, rule = found[name]
        digest.update(repr((name, first, transitions, rule)).encode())
        tail = parse_posix_rule(rule)
        kept = trim_redundant_tail(name, first, transitions, tail)
        offsets = [first]
        for _, offset in kept:
            if offset not in offsets:
                offsets.append(offset)
        encoded = encode_transitions(kept, offsets)
        assert decode_transitions(encoded, offsets) == kept, name
        if tail[1]:
            last = kept[-1][0]
            trailing = [
                x for x in expand_rule_transitions(tail, range(1900, 2101))
                if last < x[0] <= transitions[-1][0]
            ]
            assert kept + trailing == transitions, name
            daylight, start, end = tail[1]
            fmt_day = lambda d: "{ month: %d, week: %d, weekday: %d, second: %d }" % d
            rule_text = (
                f"Some({{ standard: {tail[0]}, daylight: {daylight}, "
                f"start: {fmt_day(start)}, end: {fmt_day(end)} }})"
            )
        else:
            rule_text = "None"
        zone_entries.append(
            f'  "{name}": {{ offsets: {offsets}, transitions: "{encoded}", dst_rule: {rule_text} }},'
        )
    digest.update(repr(sorted(aliases.items())).encode())

    with open(target, "w") as out:
        out.write(
            f"""// Generated by scripts/gen_zones.py from the IANA Time Zone Database (public domain).
// Do not edit by hand.
//
// Version {version}, {len(zone_entries)} canonical zones and {len(aliases)} aliases.
// Source SHA-256: {digest.hexdigest()}

///|
/// Embedded IANA TZDB release identifier.
pub let tzdb_version : String = "{version}"

///|
/// Canonical IANA time zones with packed historical transitions and POSIX tail DST rules.
let tzdb_zones : Map[String, TimeZone] = {{
"""
        )
        out.write("\n".join(zone_entries))
        out.write(
            "\n}\n\n///|\n/// IANA zone alias links mapped to their canonical zone name.\n"
            "let tzdb_aliases : Map[String, String] = {\n"
        )
        out.write("\n".join(f'  "{alias}": "{aliases[alias]}",' for alias in sorted(aliases)))
        out.write("\n}\n")
    print(
        version,
        len(zone_entries),
        "zones",
        len(aliases),
        "aliases",
        sum(len(z) for z in zone_entries),
        "characters",
    )


if __name__ == "__main__":
    main(*sys.argv[1:])
