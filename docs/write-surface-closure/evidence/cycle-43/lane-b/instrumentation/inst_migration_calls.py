import sys, re
root = sys.argv[1]
total = 0
for rel in ["src/migration/keyset_batch.mbt", "src/migration/recompute_executor.mbt"]:
    p = root + "/" + rel
    lines = open(p).read().split("\n")
    out = []
    i = 0
    while i < len(lines):
        ln = lines[i]
        out.append(ln)
        m = re.match(r"^( *)apply_migration_computation_output_in_tx\($", ln)
        if m:
            ind = m.group(1)
            i += 1
            while lines[i] != ind + ")":
                out.append(lines[i]); i += 1
            out.append(ind + "  wsc_ctx=Some(comp_ctx),")
            out.append(lines[i])
            total += 1
        i += 1
    open(p, "w").write("\n".join(out))
print("call sites:", total)
