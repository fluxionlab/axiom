#!/usr/bin/env node
/**
 * Executable Q-04 contract matrix verifier (Contracts 1, 2, 3) for fluxionlab/axiom.
 *
 * Runs real `moon test -v --target native` and `moon test -v --target js`,
 * parses test results, maps `[Q04-C<n>-<id>]` tags against the authoritative 18-cell
 * Q-04 contract registry, rejects unknown tags as UNKNOWN, and invokes `check_q04_gates.mjs`.
 *
 * Usage:
 *   node docs/axiom-computations-full/reference/check_q04_contracts.mjs [repo_root]
 *     [--contract 1|2|3|all] [--pkg <subpkg>] [--fuzz-seeds <N>] [--skip-gates] [--skip-write-boundary]
 */
import path from "node:path";
import fs from "node:fs";
import { spawnSync } from "node:child_process";

const argv = process.argv.slice(2);
let repoRoot = process.cwd();
let contractFilter = "all";
let pkgArg = "src/computations";
let fuzzSeeds = null;
let skipGates = false;
let skipWriteBoundary = false;

for (let i = 0; i < argv.length; i++) {
  const a = argv[i];
  if (a === "--contract" && i + 1 < argv.length) {
    contractFilter = argv[++i];
  } else if (a === "--pkg" && i + 1 < argv.length) {
    pkgArg = argv[++i];
  } else if (a === "--all-pkgs") {
    pkgArg = null;
  } else if (a === "--fuzz-seeds" && i + 1 < argv.length) {
    fuzzSeeds = argv[++i];
  } else if (a === "--skip-gates") {
    skipGates = true;
  } else if (a === "--skip-write-boundary") {
    skipWriteBoundary = true;
  } else if (!a.startsWith("--")) {
    repoRoot = a;
  }
}
repoRoot = fs.existsSync(repoRoot) ? fs.realpathSync(repoRoot) : path.resolve(repoRoot);

const CONTRACT_CELLS = [
  // Contract 1 (Core Goal 1: Data-driven synchronous computations & strict plan_incremental, 7 cells)
  {
    id: "Q04-C1-A1",
    contract: "1",
    desc: "Count across global/property/relation-property, Filtered*/Merged* views, symmetric relations, and nested agg-over-agg with ExecutionTrace incremental assertions on SQLite & PG",
  },
  {
    id: "Q04-C1-A2",
    contract: "1",
    desc: "Summation & WeightedSummation (global + property, inline FK + join-table weight/value, NULL-as-0, custom callbacks, strict Incremental trace without hidden full scans) on SQLite & PG",
  },
  {
    id: "Q04-C1-A3",
    contract: "1",
    desc: "Average (global + property, transactional sum/count state in _RealDictionary_, atomic rollback on abort, empty-set & NULL boundaries, incremental vs full equivalence) on SQLite & PG",
  },
  {
    id: "Q04-C1-A4",
    contract: "1",
    desc: "Every (not_empty=false/true) & Any short-circuit Incremental vs explicit IncrementalPlan::FullRecompute/FullRecomputeFallback on irreversible boundaries (last false/true deleted or flipped) on SQLite & PG",
  },
  {
    id: "Q04-C1-T1",
    contract: "1",
    desc: "Transform DataTrack across Entity, Relation, and Property scopes (initial full projection, incremental create/update/delete alignment & orphan cleanup, array output, downstream propagation, rollback) on SQLite & PG",
  },
  {
    id: "Q04-C1-R1",
    contract: "1",
    desc: "RealTime (global + property, injectable ManualClock + Controller::recompute_time_dependent _ClockTick_, last/next_recompute_time persistence, skip before threshold, recompute across threshold, data_deps trigger) on SQLite & PG",
  },
  {
    id: "Q04-C1-D1",
    contract: "1",
    desc: "RealDictionary global derivation (RecordDep/PropertyDep/DictionaryDep), Custom data-track (plan_incremental, use_last_value, Async pass-through, fail-fast missing callback), and full 12-operator strict registry on SQLite & PG",
  },

  // Contract 2 (Core Goal 2: Event-driven synchronous computations & concurrent monotonic sequences, 5 cells)
  {
    id: "Q04-C2-S1",
    contract: "2",
    desc: "StateMachine (Entity/Relation Property + Global) with transactional persisted current_state, dynamic compute_value (counter & non-injective values), trigger_match/keys/compute_target, illegal skip & ambiguity fail-fast on SQLite & PG",
  },
  {
    id: "Q04-C2-S2",
    contract: "2",
    desc: "StateMachine on Entity and Relation scopes producing derived entity/relation mutations with downstream propagation and transactional rollback on SQLite & PG",
  },
  {
    id: "Q04-C2-T2",
    contract: "2",
    desc: "Transform EventTrack across Entity, Relation, and Property scopes (overlapping event_deps dedup to single invocation, array/null outputs, chained downstream aggregation) on SQLite & PG",
  },
  {
    id: "Q04-C2-Q1",
    contract: "2",
    desc: "ScopedSequence (ScalarScope + RefScope incl. dotted paths, initial_value, step, match_exp filter without burning numbers, initialize_from seeding, tx rollback, plus Phase B allow_manual_value validation on ERStorage+Scheduler and DerivedFieldGuard enforcement on Controller per D-05/O-01) on SQLite & PG",
  },
  {
    id: "Q04-C2-Q2",
    contract: "2",
    desc: "ScopedSequence real PostgreSQL multi-connection concurrency (same new & existing scope, strictly monotonic, zero duplicates, rollback-safe) + Custom event-track on SQLite & PG",
  },

  // Contract 3 (Core Goal 3: Dual-track generative fuzz oracles & bad-truth qualification, 6 cells)
  {
    id: "Q04-C3-F1",
    contract: "3",
    desc: "computation_generative_fuzz on SQLite (mulberry32, >=40 CI / >=150 extended seeds, multi-level agg-over-agg + Filtered* + Transform-derived-entity reconciled every step against fresh-DB full-recompute oracle + ExecutionTrace)",
  },
  {
    id: "Q04-C3-F2",
    contract: "3",
    desc: "computation_generative_fuzz on real PostgreSQL 127.0.0.1:55439 (>=40 CI / >=150 extended seeds, fresh-DB full-recompute oracle reconciliation)",
  },
  {
    id: "Q04-C3-F3",
    contract: "3",
    desc: "computation_generative_fuzz bad-truth sensitivity qualification (corrupted incremental delta / stale average / flipped Every boundary fails immediately with seed+step)",
  },
  {
    id: "Q04-C3-E1",
    contract: "3",
    desc: "event_computation_generative_fuzz on SQLite (mulberry32, >=40 CI / >=150 extended seeds, multi-node StateMachine name+counter + ScopedSequence + EventTrack Transform + chained Count reconciled against pure event-folding oracle)",
  },
  {
    id: "Q04-C3-E2",
    contract: "3",
    desc: "event_computation_generative_fuzz on real PostgreSQL 127.0.0.1:55439 (>=40 CI / >=150 extended seeds, pure event-folding oracle reconciliation)",
  },
  {
    id: "Q04-C3-E3",
    contract: "3",
    desc: "event_computation_generative_fuzz bad-truth sensitivity qualification (injected missing transition / duplicate event-dep fire / sequence collision fails immediately with seed+step)",
  },
];

const CELL_BY_ID = new Map(CONTRACT_CELLS.map((c) => [c.id, c]));

const env = {
  ...process.env,
  PATH: `${process.env.HOME}/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:${process.env.PATH || ""}`,
  NODE_PATH: path.join(repoRoot, "node_modules"),
};
if (fuzzSeeds !== null) {
  env.AXIOM_FUZZ_SEEDS = String(fuzzSeeds);
}

function runMoonTest(target) {
  const args = ["test", "-v", "--target", target];
  if (pkgArg) args.push(pkgArg);
  const t0 = performance.now();
  const proc = spawnSync("moon", args, {
    cwd: repoRoot,
    env,
    encoding: "utf8",
    maxBuffer: 64 * 1024 * 1024,
  });
  const elapsedMs = Number((performance.now() - t0).toFixed(2));
  const combined = `${proc.stdout || ""}\n${proc.stderr || ""}`;
  const lineRe = /^\[[^\]]+\]\s+test\s+([^\s]+)\s+\("([^"]+)"\)\s+(ok|failed.*)$/gm;
  const tests = [];
  for (const m of combined.matchAll(lineRe)) {
    tests.push({
      loc: m[1],
      name: m[2],
      status: m[3].startsWith("ok") ? "ok" : "failed",
      rawStatus: m[3],
    });
  }
  const summaryRe = /Total tests:\s*(\d+),\s*passed:\s*(\d+),\s*failed:\s*(\d+)/g;
  let total = 0;
  let passed = 0;
  let failed = 0;
  for (const m of combined.matchAll(summaryRe)) {
    total += Number(m[1]);
    passed += Number(m[2]);
    failed += Number(m[3]);
  }
  return {
    target,
    exitCode: proc.status ?? 1,
    elapsedMs,
    total,
    passed,
    failed,
    tests,
    stderrTail: proc.status !== 0 ? combined.slice(-1600) : "",
  };
}

const t0 = performance.now();
const nativeRun = runMoonTest("native");
const jsRun = runMoonTest("js");

const tagRe = /\[(Q04-[A-Z0-9-]+)\]/g;
const unknownTags = new Map();
const cellHits = new Map(
  CONTRACT_CELLS.map((c) => [
    c.id,
    { nativeOk: 0, nativeFail: 0, jsOk: 0, jsFail: 0, tests: [] },
  ])
);

function ingestRun(run, targetKey) {
  for (const t of run.tests) {
    for (const m of t.name.matchAll(tagRe)) {
      const id = m[1];
      if (!CELL_BY_ID.has(id)) {
        if (!unknownTags.has(id)) unknownTags.set(id, []);
        unknownTags.get(id).push(`${targetKey}:${t.name}`);
        continue;
      }
      const bucket = cellHits.get(id);
      if (targetKey === "native") {
        if (t.status === "ok") bucket.nativeOk += 1;
        else bucket.nativeFail += 1;
      } else {
        if (t.status === "ok") bucket.jsOk += 1;
        else bucket.jsFail += 1;
      }
      if (!bucket.tests.includes(t.name)) bucket.tests.push(t.name);
    }
  }
}

ingestRun(nativeRun, "native");
ingestRun(jsRun, "js");

const selectedCells =
  contractFilter === "all"
    ? CONTRACT_CELLS
    : CONTRACT_CELLS.filter((c) => c.contract === contractFilter);

const cellResults = [];
let passedCells = 0;
let failedCells = 0;
for (const cell of selectedCells) {
  const h = cellHits.get(cell.id);
  const ok =
    h.nativeOk >= 1 &&
    h.jsOk >= 1 &&
    h.nativeFail === 0 &&
    h.jsFail === 0 &&
    h.nativeOk === h.jsOk;
  if (ok) passedCells += 1;
  else failedCells += 1;
  cellResults.push({
    id: cell.id,
    contract: cell.contract,
    status: ok ? "pass" : h.nativeOk + h.jsOk + h.nativeFail + h.jsFail === 0 ? "missing" : "fail",
    nativeOk: h.nativeOk,
    nativeFail: h.nativeFail,
    jsOk: h.jsOk,
    jsFail: h.jsFail,
    tests: h.tests,
  });
}

let allPassedCount = 0;
for (const cell of CONTRACT_CELLS) {
  const h = cellHits.get(cell.id);
  if (
    h.nativeOk >= 1 &&
    h.jsOk >= 1 &&
    h.nativeFail === 0 &&
    h.jsFail === 0 &&
    h.nativeOk === h.jsOk
  ) {
    allPassedCount += 1;
  }
}

let gatesReport = { skipped: true };
let gatesExit = 0;
if (!skipGates) {
  const gatesScript = path.join(
    repoRoot,
    "docs/axiom-computations-full/reference/check_q04_gates.mjs"
  );
  const gateArgs = [gatesScript, repoRoot];
  if (skipWriteBoundary) gateArgs.push("--skip-write-boundary");
  const gProc = spawnSync("node", gateArgs, {
    cwd: repoRoot,
    env,
    encoding: "utf8",
  });
  gatesExit = gProc.status ?? 1;
  try {
    gatesReport = JSON.parse(gProc.stdout || "{}");
  } catch {
    gatesReport = { rawStdout: gProc.stdout, rawStderr: gProc.stderr };
  }
}

const report = {
  repoRoot,
  contractFilter,
  pkgArg: pkgArg || "all",
  fuzzSeeds: fuzzSeeds !== null ? Number(fuzzSeeds) : 40,
  nativeSummary: {
    exitCode: nativeRun.exitCode,
    total: nativeRun.total,
    passed: nativeRun.passed,
    failed: nativeRun.failed,
    elapsedMs: nativeRun.elapsedMs,
    stderrTail: nativeRun.stderrTail,
  },
  jsSummary: {
    exitCode: jsRun.exitCode,
    total: jsRun.total,
    passed: jsRun.passed,
    failed: jsRun.failed,
    elapsedMs: jsRun.elapsedMs,
    stderrTail: jsRun.stderrTail,
  },
  selectedCellCount: selectedCells.length,
  passedCells,
  failedCells,
  q04ContractCellsPassing: allPassedCount,
  q04ContractCellsTotal: CONTRACT_CELLS.length,
  unknownCount: unknownTags.size,
  unknownTags: Object.fromEntries(unknownTags.entries()),
  cells: cellResults,
  gatesExit,
  gatesSummary: gatesReport.skipped
    ? { skipped: true }
    : {
        discoveredCount: gatesReport.discoveredCount,
        passedCount: gatesReport.passedCount,
        failedCount: gatesReport.failedCount,
        unknownCount: gatesReport.unknownCount,
        writeBoundary: gatesReport.writeBoundary,
        pgIsolation: gatesReport.pgIsolation,
      },
  elapsedMs: Number((performance.now() - t0).toFixed(2)),
};

console.log(JSON.stringify(report, null, 2));

const hardFail =
  nativeRun.exitCode !== 0 ||
  jsRun.exitCode !== 0 ||
  unknownTags.size > 0 ||
  failedCells > 0 ||
  gatesExit !== 0;

if (hardFail) {
  process.exit(1);
}
