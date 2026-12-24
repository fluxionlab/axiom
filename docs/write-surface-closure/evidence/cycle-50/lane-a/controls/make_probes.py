#!/usr/bin/env python3
"""Writes the event-channel probes of cycles 42-44 for one side of the step.

usage: python3 -I make_probes.py <base|step> <evidence dir> <out dir>

base  the probes as they were committed, plus the asynchronous bindings that the
      probes' async definitions need since 1b09462 (F: `ah_score`; N9: the same
      target under the binding id `ah_score_decl`; Q: `q_score`).
step  the same, with every event payload handed to the five removed positions
      dropped: `X::Mutations(e)` / `X::SyncMutations(e)` becomes the bare marker
      (`e` is still evaluated when it is a call that writes: `write_score(..)`),
      and the batch method answers `true` / `false`. Nothing else changes, so a
      step that forged an event on the base side hands over nothing here.
"""
import re, sys
from pathlib import Path

mode, ev, out = sys.argv[1], Path(sys.argv[2]), Path(sys.argv[3])
assert mode in ("base", "step")
out.mkdir(parents=True, exist_ok=True)

def sub(s, old, new, n=1):
    assert s.count(old) == n, (s.count(old), old)
    return s.replace(old, new)

def binding(bid, entity, prop, name):
    return f"""@axiom.ComputationBinding::new(
        id=Some("{bid}"),
        target=@axiom.BindingTarget::Property(record="{entity}", property="{prop}"),
        spec=@axiom.ComputationSpec::Custom(
          @axiom.CustomComputationSpec::new(name="{name}", async_config=Some(@axiom.AsyncConfig::new())),
        ),
      )"""

def strip_payloads(s):
    n = 0
    res, i = [], 0
    for m in re.finditer(r"@axiom\.\w+::(?:Sync)?Mutations\(", s):
        if m.start() < i:
            raise SystemExit("nested payload")
        res.append(s[i:m.start()])
        d, j, instr = 1, m.end(), False
        while d:
            c = s[j]
            if instr:
                if c == "\\": j += 1
                elif c == '"': instr = False
            elif c == '"': instr = True
            elif c in "([{": d += 1
            elif c in ")]}": d -= 1
            j += 1
        head, arg = s[m.start():m.end() - 1], s[m.end():j - 1].strip()
        res.append("{ let _ = " + arg + "\n " + head + " }" if arg.startswith("write_score(") else head)
        i, n = j, n + 1
    res.append(s[i:])
    return "".join(res), n

sources = {
    "c42b": ev / "cycle-42/lane-b/probes/probes.mbt.txt",
    "c43b": ev / "cycle-43/lane-b/probes/probes-c43b.mbt.txt",
    "acc43": ev / "cycle-43/lane-b/acceptor/probes-acc43.mbt.txt",
    "c44b": ev / "cycle-44/lane-b/probes/probes.mbt.txt",
}
for key, p in sources.items():
    s = p.read_text(encoding="utf-8")
    if key == "c42b":
        s = sub(s, "      computation_bindings=[app],\n",
                "      computation_bindings=[app, " + binding("ah_score", "AH", "score", "ah_score") + "],\n")
        s = sub(s, '@axiom.SchemaModule::new("n9", entities=[trig, log, ah], computation_bindings=[\n',
                '@axiom.SchemaModule::new("n9", entities=[trig, log, ah], computation_bindings=[\n'
                + binding("ah_score_decl", "AH", "score", "ah_score") + ",\n")
    if key == "c43b":
        s = sub(s, '@axiom.SchemaModule::new("c43b_q", entities=[qh])',
                '@axiom.SchemaModule::new("c43b_q", entities=[qh], computation_bindings=['
                + binding("q_score", "QH", "score", "q_score") + "])")
    n = 0
    if mode == "step":
        s, n = strip_payloads(s)
        if key == "c43b":
            s = sub(s, "    return None\n  }\n  Some([\n", "    return false\n  }\n  let _ = ([\n")
            s = sub(s, '      ("code", @axiom.SqlValue::Text("forged-b")),\n    ]),\n  ])\n}',
                    '      ("code", @axiom.SqlValue::Text("forged-b")),\n    ]),\n  ])\n  true\n}')
    (out / f"wsc_c50a_{key}_test.mbt").write_text(s, encoding="utf-8")
    print(f"{key}: {n} payloads dropped")
