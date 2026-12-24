import re, sys
path = sys.argv[1]
src = open(path).read()

methods = ["create_owned_entity","update_owned_entity","upsert_owned_entity_by_key","delete_owned_entity",
  "create_owned_relation","update_owned_relation_by_id","delete_owned_relation","update_owned_property",
  "atomic_delta_owned","compare_and_set_owned","compare_and_set_relation_owned","advance_external_process_fence"]
for m in methods:
    head = "pub async fn ComputationContext::" + m + "("
    i = src.index(head)
    j = src.index("\n}\n", i)
    block = src[i:j+1]
    lines = block.split("\n")
    idx = None
    for k, ln in enumerate(lines):
        if re.match(r"^  [^ ]", ln) and not ln.strip().startswith((")", "}")):
            idx = k
    assert idx is not None, m
    lines[idx] = "  let wsc_from = emitted.length()\n  let wsc_r = " + lines[idx][2:]
    lines.append("  self.wsc_record_from(emitted, wsc_from)\n  wsc_r")
    src = src[:i] + "\n".join(lines) + src[j+1:]

# struct field
src = src.replace("""  priv auto_created_host_events : Array[@storage.RecordMutationEvent]?
}
""", """  priv auto_created_host_events : Array[@storage.RecordMutationEvent]?
  priv event_ledger : WscEventLedger
}
""", 1)
# constructors: every literal has `auto_created_host_events...` as its last field
n_before = src.count("event_ledger: WscEventLedger::fresh()")
src = re.sub(r"(\n    auto_created_host_events(: [^\n]*)?,\n  \})", lambda mo: mo.group(0).replace(",\n  }", ",\n    event_ledger: WscEventLedger::fresh(),\n  }"), src)
print("literals patched:", src.count("event_ledger: WscEventLedger::fresh()") - n_before, file=sys.stderr)
open(path, "w").write(src)
