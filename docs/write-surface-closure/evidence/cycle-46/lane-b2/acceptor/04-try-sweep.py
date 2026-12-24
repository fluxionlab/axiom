import re, sys, glob, os
# One-off sweep (cycle 46 lane B second batch acceptor): for every deleted direct-write call that sits inside a
# `try {` block (or `try` expression) of a unit, print the statements between the opening `try` and the call,
# so a reader can see whether anything before the call can raise (setup(), dispatch, another write).
CALL = re.compile(r'\b(\w+)\.(create_fact|create_facts_batch|update_fact|delete_fact|create_relation|update_relation|delete_relation)\(')
d = sys.argv[1]
for path in sorted(glob.glob(os.path.join(d, 'C2-*.txt'))):
    unit = os.path.basename(path)[:-4]
    rows = [l.rstrip('\n').split('\t', 1) for l in open(path)]
    rows = [(int(n), t) for n, t in rows]
    for i, (n, t) in enumerate(rows):
        m = CALL.search(t)
        if not m or m.group(1) in ('wctx', 'act', 'raw_storage', 'storage'):
            continue
        ind = len(t) - len(t.lstrip())
        # walk up to find an enclosing `try` with smaller indentation
        j = i - 1; opener = None
        while j >= 0:
            tj = rows[j][1]; indj = len(tj) - len(tj.lstrip())
            if tj.strip() and indj < ind:
                if re.search(r'\btry\b\s*\{?\s*$', tj) or re.search(r'=\s*try\s*\{\s*$', tj):
                    opener = j; break
                if re.match(r'\s*(async )?fn\b|.*fn\(|.*\bfn\b.*\{\s*$', tj) or re.match(r'\s*(for|while|if|match)\b', tj) or tj.strip().endswith('{'):
                    ind = indj  # keep climbing through other blocks
            j -= 1
        if opener is None:
            continue
        between = [f"{rows[k][0]}: {rows[k][1].strip()}" for k in range(opener, i + 1) if rows[k][1].strip()]
        # only statements, drop pure data lines
        stmts = [b for b in between if re.search(r'\b(let|try|setup|dispatch|migrate|create_fact|update_fact|delete_fact|create_relation|update_relation|delete_relation|create_facts_batch)\b|\w+\(\)', b)]
        print(f"## {unit} call {n} ({m.group(1)}.{m.group(2)}) try@{rows[opener][0]}")
        for s in stmts: print("   ", s[:160])
