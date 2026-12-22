#!/usr/bin/env python3
"""Variants of the keys of computation state and of the refusal of the older format: E* the encoder, D* the decoder, O* the older key of
one slot, G* one access without its check, C* clearing, U* one caller that builds the older key itself, M* the migration, S* the sequence name.
usage: python3 -I mutations.py <repo> <commit, or "worktree" for the files as they are> <scratch dir> [variant ... | --patterns]
A replacement that does not match exactly once stops the variant. Native; the new tests only. EQUIVALENT names the variants no input can
tell from the step, with the reason; every other one must be caught. Builds run side by side, each in its own tree; the tests, which use
PostgreSQL, run one file at a time."""
import os, queue, re, shutil, subprocess, sys, threading
REPO, REV, SCR = sys.argv[1:4]; ONLY = sys.argv[4:]
ENV = dict(os.environ, PATH=os.path.expanduser("~/.moon/bin") + ":/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:" + os.environ["PATH"],
           AXIOM_PG_URL="postgresql://axiom:axiom@127.0.0.1:55439/axiom_default")
K, D, A, C = "src/storage/internal_state_key.mbt", "src/storage/global_state.mbt", "src/storage/atomic.mbt", "src/core/compile.mbt"
B, R, SM = "src/migration/set_backfill.mbt", "src/migration/recompute_executor.mbt", "src/migration/state_machine_migration.mbt"
WORKERS = 3; tree = SCR + "/mut52a/0"; shutil.rmtree(SCR + "/mut52a", ignore_errors=True); os.makedirs(tree)
source = f"cd {REPO} && git ls-files -co --exclude-standard -z | tar --null -T - -c" if REV == "worktree" else f"git -C {REPO} archive {REV}"
subprocess.run(f"{source} | tar -x -C {tree}", shell=True, check=True)
text = {p: open(f"{tree}/{p}", encoding="utf-8").read() for p in (K, D, A)}
V = {
 "E1  the owner has no length": [(K, '  owner.length().to_string() +\n  ":" +\n', "")],
 "E2  a part has no length": [(K, '      out.write_string(part.length().to_string())\n      out.write_string(":")\n', "")],
 "E3  the sub-key has no number of parts": [(K, '  out.write_string(parts.length().to_string())\n  out.write_string(":")\n', "")],
 "E4  the owner is not escaped": [(K, "  let owner = escape_key_part(owner)\n", "")],
 "E5  a part is not escaped": [(K, "    let part = escape_key_part(part)\n", "")],
 "E6  a backslash is not escaped": [(K, "    } else if unit == '\\\\' {\n      \"\\\\\\\\\"\n", "")],
 "E7  a NUL is not escaped": [(K, "    let escaped = if unit == 0 {\n      \"\\\\0\"\n    } else if unit", "    let escaped = if unit")],
 "E8  half a surrogate pair is not escaped": [(K, "    } else if is_unpaired_surrogate(raw, i) {\n      \"\\\\u\" + unit.to_string(radix=16)\n", "")],
 "E9  two kinds share a name": [(K, '    ProjectionSource => "kp_src"\n', '    ProjectionSource => "kp_key"\n')],
 "E10 no host is the host __global__": [(K, "      match host_id {\n        Some(id) => [id]\n        None => []\n", '      match host_id {\n        Some(id) => [id]\n        None => ["__global__"]\n')],
 "E11 two parts of real-time state share a name": [(K, '    Generation => "gen"\n', '    Generation => "next"\n')],
 "E12 the SQL of a key does not escape the host id": [(K, """ + " || REPLACE(" + last_part_sql + ", '\\\\', '\\\\\\\\')\"""", ' + " || " + last_part_sql')],
 "D1  other spellings of a key are read": [(K, "  if internal_state_key(owner, slot) == key {\n    Some", '  if key != "" {\n    Some')],
 "G1  a read ignores the older row": [(D, "    for row in rows {\n      if row.get(\"key\") != Some(@driver.SqlValue::Text(key)) {\n        raise older_format_error(older_key)\n      }\n    }\n", "    ignore(older_key)\n")],
 "G2  a read does not ask for the older row": [(D, "build_select_global_sql(d, for_update~, or_older=older is Some(_)),\n    params,", "build_select_global_sql(d, for_update~),\n    [params[0]],")],
 "G3  a write goes through beside an older row": [(D, "build_upsert_global_sql(d, unless_older=older is Some(_)),\n    params,", "build_upsert_global_sql(d),\n    params[:6].to_owned(),")],
 "G4  a write kept out is not reported": [(D, "older is Some(older_key) && result.rows_affected == 0L", "older is Some(older_key) && result.rows_affected < 0L")],
 "G5  a lock leaves a row beside an older one": [(D, "build_ensure_global_placeholder_sql(d, unless_older=older is Some(_)),\n      params,", "build_ensure_global_placeholder_sql(d, unless_older=false),\n      [params[0]],")],
 "G6  an increment kept out is reported as another failure": [(A, "            let _ = self.get_global_value_in_tx(tx, key)\n", "")],
 "G7  keys of the older format are used as they are": [(K, "    if key.has_prefix(family.older_prefix()) {\n      raise older_format_error(key)\n    }\n", "    ignore(family)\n")],
 "G8  a malformed key is used as it is": [(K, "    guard decode_internal_state_key(key) is Some((owner, slot)) else {\n      raise StorageError::InvalidRecord(\n        \"malformed internal state key '\" + key + \"'\",\n      )\n    }", "    guard decode_internal_state_key(key) is Some((owner, slot)) else {\n      return None\n    }")],
 "G9  a sub-key the database alters is used": [(K, "if !slot.parts().iter().all(part => stored_unchanged(d, part)) {", "if !slot.parts().iter().all(part => stored_unchanged(d, part) || part != \"\") {")],
 "G10 PostgreSQL is given a NUL": [(K, "      (d is Postgres && text.unsafe_get(i).to_int() == 0) {", "      (d is Postgres && text.unsafe_get(i).to_int() < 0) {")],
 "C1  clearing ignores older rows": [(K, "  if rows.length() > 0 {\n    raise older", "  if rows.length() < 0 {\n    raise older")],
 "C2  clearing matches by LIKE": [(K, '"instr(" + key + ", " + d.placeholder(n) + ") = 1"', 'key + " LIKE " + d.placeholder(n) + " || \'%\'"')],
 "C3  clearing takes an older owner for the start of another": [(K, 'older_params.push(@driver.SqlValue::Text(older_start + ":"))', "older_params.push(@driver.SqlValue::Text(older_start))")],
 "C4  clearing takes the older index of another owner for its own": [(K, '      older.push(key + " = " + d.placeholder(i + 1))\n', "      older.push(starts_with(i + 1))\n")],
 "C5  clearing deletes nothing": [(K, '"DELETE FROM " + table + " WHERE " + own.join(" OR ")', '"DELETE FROM " + table + " WHERE (" + own.join(" OR ") + ") AND 1 = 0"')],
 "C6  clearing deletes every kind of the owner": [(K, "internal_state_namespace(family, owner)),\n    )\n  }\n", "internal_state_marker),\n    )\n  }\n")],
 "M1  the statement for boolean counters runs with a NUL in a host id": [(B, "        if not_keys.length() > 0 {", "        if not_keys.length() < 0 {")],
 "M2  the counters of boolean aggregates are not cleared": [(B, "      clear_counters()\n      let _ = tx.execute(dict_sql", "      let _ = tx.execute(dict_sql")],
 "M4  a key with a NUL is left behind": [(B, "        if not_keys.length() > 0 {\n          clear_counters()\n", "        if not_keys.length() > 0 {\n")],
 "M3  a rebuild clears no average": [(R, "    Sum,\n    Average,\n    BooleanCounters,\n    RealTime,", "    Sum,\n    BooleanCounters,\n    RealTime,")],
 "S1  a sequence name declared twice compiles": [(C, "      if seen_sequence_names.contains(seq.name) {", '      if seen_sequence_names.contains(seq.name) && seq.name == "" {')],
 "S2  the same name with another step compiles": [(C, "seen_sequence_names.contains(seq.name)", "seen_sequence_names.contains(seq.name + seq.step.to_string())"), (C, "seen_sequence_names[seq.name] = true", "seen_sequence_names[seq.name + seq.step.to_string()] = true")],
}
def upto(s, a, n):
    i = s.index(a); return s[i:i + n]
for m in re.finditer(r"              no_older_row_sql\(d, d\.placeholder\(2\)\)\n", text[A]):
    n = 1 + sum(k.startswith("G11") for k in V); at = m.start()
    # The seed of an increment, by an integer and by a float; the text around makes the match unique.
    head = text[A][at - 330:at]; V[f"G11.{n} an increment leaves a row beside an older one"] = [(A, head + m.group(0), head + '              no_older_row_sql(d, d.placeholder(2)) + " OR 1 = 1"\n')]
older = text[K][text[K].index("fn older_internal_state_key("):text[K].index("fn older_format_error(")]
for arm in ("JoinItem", "ProjectionKey", "ProjectionSource", "TransformSource", "TransformIndex", "SequenceCounter", "RealTime", "Sum"):
    i = older.index("    " + arm); j = older.index("=>", i) + 2
    V[f"O  the older key of {arm} is not known"] = [(K, older, older[:j] + ' "?" +' + older[j:])]
for path, name, old in (
    ("summation", "sum_state_key", '"__axiom_sum__:" + handle_id + ":" + host_id.unwrap_or("__global__")'),
    ("average", "avg_state_key", '"__axiom_avg__:" + handle_id + ":" + host_id.unwrap_or("__global__")'),
    ("agg_common", "bool_state_key", '"__axiom_bool__:" + handle_id + ":" + host_id.unwrap_or("__global__")'),
    ("agg_common", "agg_item_state_key", '"__axiom_agg_item__:" + handle_id + ":" + host_id + ":" + link_id'),
    ("extremum", "extremum_state_key", '"__axiom_ext__:" + handle_id + ":" + host_id.unwrap_or("__global__")'),
    ("state_machine", "sm_state_key", '"__axiom_sm__:" + handle_id + ":" + host_id.unwrap_or("__global__")'),
    ("real_time", "rt_last_time_key", '"__axiom_rt__:" + handle_id + ":" + rt_host_key(host_id) + ":last"'),
    ("real_time", "rt_next_time_key", '"__axiom_rt__:" + handle_id + ":" + rt_host_key(host_id) + ":next"'),
    ("real_time", "rt_gen_key", '"__axiom_rt__:" + handle_id + ":" + rt_host_key(host_id) + ":gen"'),
    ("keyed_projection", "kp_source_state_key", '"__axiom_kp_src__:" + handle_id + ":" + source_alias + ":" + source_id'),
    ("keyed_projection", "kp_key_state_key", '"__axiom_kp_key__:" + handle_id + ":" + canonical_key_id'),
    ("transform", "tf_source_state_key", '"__axiom_tf__:" + handle_id + ":" + source_id'),
    ("transform", "tf_source_index_key", '"__axiom_tf_idx__:" + handle_id'),
    ("scoped_sequence", "seq_counter_key", '"__axiom_seq__:" + seq_name + ":" + canonical_scope_json'),
    ("../migration/state_machine_migration", "sm_migration_state_key", '"__axiom_sm__:" + handle_id + ":" + host_id.unwrap_or("__global__")')):
    p = os.path.normpath(f"src/computations/{path}.mbt"); s = open(f"{tree}/{p}", encoding="utf-8").read()
    i = s.index(f"fn {name}("); body = s[i:s.index("\n}\n", i) + 3]; brace = body.index("{\n") + 2
    V[f"U  {name} builds the older key"] = [(p, body, body[:brace] + "  " + old + "\n}\n")]
EQUIVALENT = {"M2": "both callers of the set-based rebuild clear every kind of the same owner first, in the same transaction"}
FILES = {"core": "src/core/scoped_sequence_name_owner_test.mbt", "storage": "src/storage/internal_state_key_test.mbt",
         "scenarios": "src/internal_state_key_test.mbt", "joined": "src/internal_state_key_joined_test.mbt",
         "migration": "src/migration/internal_state_key_wbtest.mbt"}
UNREACHABLE = re.compile(r"too many clients|remaining connection slots|53300|ConnectionFailed|onnection refused|could not connect|server closed the connection|timed? ?out", re.I)
def moon(root, *a):
    p = subprocess.run(["moon", "test", "--target", "native", *a], cwd=root, env=ENV, capture_output=True, text=True); return p.stdout + p.stderr
def run(root, name, edits):
    saved = {}
    for path, old, new in edits:
        f = f"{root}/{path}"; s = open(f, encoding="utf-8").read(); saved.setdefault(f, s)
        want = 2 if name.startswith("G6 ") else 1
        if s.count(old) != want:
            for g, t in saved.items(): open(g, "w", encoding="utf-8").write(t)
            return f"{s.count(old)} matches in {path}: {old[:90]!r}", []
        open(f, "w", encoding="utf-8").write(s.replace(old, new))
    by, note = [], ""
    for label, t in FILES.items():
        moon(root, "--build-only", t)
        # A failure to reach the server, or a time-out of a loaded machine, says nothing about the variant: run the file again.
        for _ in range(4):
            with POSTGRES: o = moon(root, t)
            if not UNREACHABLE.search(o): break
        else: note = f"{label}: the server could not be reached in four runs"; break
        total = [l for l in o.splitlines() if l.startswith("Total tests")]
        if not total and "PanicError" in o: by.append(f"{label} ends the test process"); continue
        if not total: note = "DOES NOT RUN: " + " ".join(l.strip() for l in o.splitlines() if "Error" in l or "╰" in l)[:300]; break
        n = int(total[-1].rstrip(".").split("failed: ")[1])
        if n: by.append(f"{label} {n}")
    for f, s in saved.items(): open(f, "w", encoding="utf-8").write(s)
    return note, by
if ONLY == ["--patterns"]:
    bad = [(n, p, open(f"{tree}/{p}", encoding="utf-8").read().count(o)) for n, e in V.items() for p, o, _ in e]
    bad = [b for b in bad if b[2] != (2 if b[0].startswith("G6 ") else 1)]; print(len(V), "variants; patterns that do not match:", bad); sys.exit(bool(bad))
POSTGRES = threading.Lock(); jobs = queue.Queue(); done = {}
todo = [("none (the step itself)", [])] + [(n, e) for n, e in V.items() if not ONLY or any(n.startswith(o) for o in ONLY)]
for j in todo: jobs.put(j)
for w in range(1, WORKERS): shutil.copytree(tree, f"{SCR}/mut52a/{w}")
def worker(w):
    while True:
        try: name, edits = jobs.get_nowait()
        except queue.Empty: return
        note, by = run(f"{SCR}/mut52a/{w}", name, edits)
        why = next((r for k, r in EQUIVALENT.items() if name.startswith(k + " ")), None); ok = bool(by) == (bool(edits) and not why) and not note
        done[name] = ok, f"{'caught' if by else 'passes'}{'' if ok else '  <-- NOT AS EXPECTED'}  {name}: {note or ', '.join(by) or 'none'}{'  (equivalent: ' + why + ')' if why else ''}"
        print(done[name][1], file=sys.stderr, flush=True)
ts = [threading.Thread(target=worker, args=(w,)) for w in range(WORKERS)]
for t in ts: t.start()
for t in ts: t.join()
print(f"# {REV}: {len(todo) - 1} variants, {sum(n != todo[0][0] and v[1].startswith('caught') for n, v in done.items())} caught")
for n, _ in todo: print(done[n][1])
sys.exit(0 if all(v[0] for v in done.values()) else 1)
