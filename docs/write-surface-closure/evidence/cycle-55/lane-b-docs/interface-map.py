"""Gives every row of interface-diff.tsv its section of upgrade-notes.md.

    python3 interface-map.py > interface-map.tsv

The first rule that matches decides. A row no rule matches ends the run, and so
does a rule no row needs, and a section the notes do not have. Symbols the
application has to do something about must also be named in the notes, by their
last part or by one of the shortened forms the notes use (`create*`).
"""
import csv, os, re, sys

HERE = os.path.dirname(os.path.abspath(__file__))
NOTES = open(os.path.join(HERE, "../../../upgrade-notes.md"), encoding="utf-8").read()
NONE = "不影响应用"

RULES = [
    # (package, symbol, change, section)
    ("", r"InsufficientIsolation", "", "3"),
    ("", r"schedule_erase_subject", "", "3"),
    ("", r"OlderInternalState", "", "10"),
    ("", r"BusinessTransactionBoundaryCode\.", "", "2"),
    ("", r"ComputationTimer\b|own_timer|TimerScheduleRequest|schedule_timer", "", "5.4"),
    ("", r"InternalStateSlot|RealTimePart|internal_state(_|$)(?!key|name)", "changed|capability added|^added$", "5.3"),
    ("", r"^internal_state_key$", "", "1.1"),
    ("", r"[Bb]lob", "", "9"),
    ("", r"notify_pii_erasure", "", "9"),
    ("", r"^StorageTransactionScope|run_in_storage_transaction|with_transaction", "", "2"),
    ("runtime", r"^TestWriter|test_writer", "", "2"),
    ("", r"^(Controller|BusinessTransactionScope|TransactionalAuditContext|ManagedRuntime)::"
         r"(create|update|delete|atomic)_", "removed", "2"),
    ("runtime", r"^Controller::(claim|finish)_idempotency_in_tx|^Controller::(propagate_mutations|notify_before_commit)"
                r"|run_in_retryable_framework_transaction|^Scheduler::|^ComputationContext::new$", "", "5.1"),
    ("runtime", r"register_(computation|handle|declared_computation|declared_handle)$", "", "5.1"),
    ("runtime", r"^Controller::(driver|read_replica_driver)$|^Controller[.:]+storage$", "", "6"),
    ("", r"table_map$|source_map$", "removed|capability added", "5.6"),
    ("storage", r"^ERStorage::", "capability added", "2"),
    ("", r"Mutations$|StateMutationFn|register_state_mutation|compute_batch_incremental", "", "5.2"),
    ("async_computations", r"AsyncComputationEngine", "", "6"),
    ("runtime", r"on_registered|keeps_tasks_of", "", "6"),
    ("", r"computation_id$|accepts_manual_value|canonical_target_properties|declared_sequence", "^added$", "10"),
    ("runtime", r"advance_external_process_fence|ensure_group_host_by_key", "capability added", NONE + "：只有内核的引擎与内置计算调用"),
    ("", r"", "added, capability", NONE + "：新增，应用调用不到"),
    ("", r"", "^added$", "10"),
]


def main():
    rows = list(csv.reader(open(os.path.join(HERE, "interface-diff.tsv"), encoding="utf-8"), delimiter="\t"))
    sections = set(re.findall(r"^##+ (\d+(?:\.\d+)?)[ .]", NOTES, re.M))
    used, out, unnamed = set(), [], []
    short = [re.compile(re.escape(s).replace(r"\*", r"\w*") + "$")
             for s in re.findall(r"`(?:\w+::)?(\w+\*\w*)", NOTES)]
    for row in rows:
        package, symbol, change = row[0], row[1], row[2]
        for i, (p, s, c, where) in enumerate(RULES):
            if (not p or p == package) and re.search(s, symbol) and re.search(c, change):
                break
        else:
            sys.exit("no section: " + "\t".join(row[:3]))
        used.add(i)
        if not where.startswith(NONE):
            if where not in sections:
                sys.exit("the notes have no section " + where)
            last = re.split(r"::|\.", symbol)[-1]
            if where != "10" and change != "added" and not re.search(r"\b" + last + r"\b", NOTES) \
                    and not any(s.match(last) for s in short):
                unnamed.append(f"{package}\t{symbol}\t{change}\t{where}")
        out.append(f"{package}\t{symbol}\t{change}\t{where}")
    idle = [RULES[i] for i in range(len(RULES)) if i not in used]
    if idle:
        sys.exit("rules no row needs: " + repr(idle))
    print("\n".join(out))
    print(f"{len(out)} rows; not named in the notes: {len(unnamed)}", file=sys.stderr)
    print("\n".join(unnamed), file=sys.stderr)


main()
