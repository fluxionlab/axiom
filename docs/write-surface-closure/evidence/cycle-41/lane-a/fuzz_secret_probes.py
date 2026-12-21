#!/usr/bin/env python3
# One-off for M-04 step (3) (cycle 41, lane A): does the rewritten FuzzJob fixture keep the `secret_token` behaviour of
# the baseline? Two probes on three trees, each a detached worktree under <scratch-dir> (removed afterwards):
#   T0 = <pre-step commit> (85b5b54, the fixture before this step)
#   T1 = <step commit> (7186421, the fixture as first rewritten: the state machine reads `secret_token` from the event payload)
#   T2 = <step commit> with the working tree's managed_effects_generative_fuzz_test.mbt copied in (secret sent as a tag)
# Probe A (row value): after every CreateFuzzJob* and RetryFuzzJob dispatch the runner reads the FuzzJob row and prints
#   whether its `secret_token` equals the value the oracle records (`sec`). Lines `PROBE <kind> same|DIFF(...)`.
# Probe B (stripping exercised): `build_redacted_record_json` in src/async_computations/outbox.mbt stops removing `@secret`
#   columns (and plaintext secret values) -- B-create: only for Create mutation events; B-all: for every event. The fuzz
#   must fail on a tree whose fixture puts the secret where the outbox can see it.
# Each run: moon test --target native -p fluxionlab/axiom/async_computations -f 'managed_effects_generative_fuzz (mulberry32*'
# usage (repo root): python3 -I <this file> <pre-step> <step> <absolute scratch dir>
import os, re, subprocess, sys
pre, step, S = sys.argv[1:4]
ROOT = os.getcwd()
FUZZ = 'src/async_computations/managed_effects_generative_fuzz_test.mbt'
OUTBOX = 'src/async_computations/outbox.mbt'
ENV = dict(os.environ, PATH=os.path.expanduser('~/.moon/bin') + ':/Users/camus/.nvm/versions/node/v26.11.1/bin:'
           '/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:' + os.environ['PATH'])


def sh(cmd, cwd=ROOT):
    return subprocess.run(cmd, shell=True, cwd=cwd, env=ENV, capture_output=True, text=True)


def tree(name, rev, fuzz_from_worktree=False):
    w = f'{S}/probe-{name}'
    sh(f'git worktree remove --force {w}')
    r = sh(f'git worktree add --quiet --detach {w} {rev}')
    assert r.returncode == 0, r.stderr
    if fuzz_from_worktree:
        open(f'{w}/{FUZZ}', 'w').write(open(f'{ROOT}/{FUZZ}').read())
    return w


def patch_probe_a(w):
    p = f'{w}/{FUZZ}'
    s = open(p).read()
    probe = '''      match
        controller
        .storage(@kernel.Cap::mint())
        .find_one(driver, "FuzzJob", @storage.MatchExp::Eq("id", @driver.SqlValue::Text(jid))) {
        Some(rec) =>
          println(
            "PROBE KIND " +
            (if mf_field_str(rec, "secret_token") == sec {
              "same"
            } else {
              "DIFF(" + mf_field_str(rec, "secret_token") + ")"
            }),
          )
        None => println("PROBE KIND row-missing")
      }
'''
    a = '      if is_queued {\n        cov.create_job_queued = cov.create_job_queued + 1'
    b = '      cov.retry_job = cov.retry_job + 1'
    assert s.count(a) == 1 and s.count(b) == 1
    s = s.replace(a, probe.replace('KIND', 'create') + a).replace(b, probe.replace('KIND', 'retry') + b)
    open(p, 'w').write(s)


def patch_probe_b(w, mode):
    p = f'{w}/{OUTBOX}'
    s = open(p).read()
    a = 'fields.each(fn(k, _v) { if !rec_secrets.contains(k) { keys.push(k) } })'
    b = '  let secret_values = extra_secret_values.copy()\n  collect_secret_plaintext_values(fields, rec_secrets, secret_values)\n'
    c = '      let payload_val = build_redacted_record_json(\n'
    assert s.count(a) == 1 and s.count(b) == 1 and s.count(c) == 1
    s = s.replace(a, 'fields.each(fn(k, _v) { if probe_strip_off.val || !rec_secrets.contains(k) { keys.push(k) } })')
    s = s.replace(b, b + '  if probe_strip_off.val {\n    secret_values.clear()\n  }\n')
    cond = 'ev.kind == @core.MutationEventKind::Create' if mode == 'create' else 'true'
    s = s.replace(c, f'      probe_strip_off.val = {cond}\n' + c)
    # switch it off again before the old record is built
    d = '      let mut payload_json = @core.canonical_json_stringify(payload_val)\n'
    assert s.count(d) == 1
    s = s.replace(d, d + ('      probe_strip_off.val = false\n' if mode == 'create' else ''))
    s += '\n///|\nlet probe_strip_off : Ref[Bool] = Ref(false)\n'
    open(p, 'w').write(s)


def run(w, label):
    r = sh("moon test --target native -p fluxionlab/axiom/async_computations -f 'managed_effects_generative_fuzz (mulberry32*'", cwd=w)
    out = re.sub(r'\x1b\[[0-9;]*m', '', r.stdout + r.stderr)
    probes = {}
    for m in re.finditer(r'PROBE (\w+) (same|DIFF\([^)]*\)|row-missing)', out):
        key = (m.group(1), 'same' if m.group(2) == 'same' else ('row-missing' if m.group(2) == 'row-missing' else 'DIFF'))
        probes[key] = probes.get(key, 0) + 1
    diffs = sorted(set(m.group(0) for m in re.finditer(r'PROBE \w+ DIFF\([^)]*\)', out)))[:3]
    total = re.findall(r'Total tests: [^\n]*', out)
    fail = [l.strip()[:300] for l in out.split('\n') if 'FAILED' in l or 'mf_fail' in l or 'failed:' in l][:2]
    print(f'=== {label}: exit {r.returncode}; {total[-1] if total else "no total (" + out.strip()[-300:] + ")"}')
    if probes:
        print('    probe counts: ' + ', '.join(f'{k[0]} {k[1]} {v}' for k, v in sorted(probes.items())))
    for d in diffs:
        print('    e.g. ' + d)
    for l in fail:
        print('    | ' + l)


trees = [('T0', pre, False), ('T1', step, False), ('T2', step, True)]
for name, rev, cp in trees:
    w = tree(name + '-A', rev, cp)
    patch_probe_a(w)
    run(w, f'probe A (row value) on {name} = {rev}{" + working-tree fuzz file" if cp else ""}')
    sh(f'git worktree remove --force {w}')
for name, rev, cp in [trees[0], trees[2]]:
    for mode in ('create', 'all'):
        w = tree(f'{name}-B-{mode}', rev, cp)
        patch_probe_b(w, mode)
        run(w, f'probe B-{mode} (outbox stripping off) on {name} = {rev}{" + working-tree fuzz file" if cp else ""}')
        sh(f'git worktree remove --force {w}')
    w = tree(f'{name}-ctl', rev, cp)
    run(w, f'control (no probe) on {name} = {rev}{" + working-tree fuzz file" if cp else ""}')
    sh(f'git worktree remove --force {w}')
