#!/usr/bin/env node
/**
 * Executable Q-06 contract matrix verifier (Contracts 1, 2, 3) for fluxionlab/axiom.
 *
 * Runs real `moon test -v --target native` and `moon test -v --target js`,
 * parses test results, maps `[Q06-C<n>-<id>]` tags against the authoritative 12-cell
 * Q-06 contract registry, rejects unknown `[Q06-*]` tags as UNKNOWN, and invokes `check_q06_gates.mjs`.
 *
 * Usage:
 *   node docs/axiom-async-computations/reference/check_q06_contracts.mjs [repo_root]
 *     [--contract 1|2|3|all] [--pkg <subpkg>] [--fuzz-seeds <N>] [--skip-gates] [--skip-boundary]
 */
import path from "node:path";
import fs from "node:fs";
import { spawnSync } from "node:child_process";

const argv = process.argv.slice(2);
let repoRoot = process.cwd();
let contractFilter = "all";
let pkgArg = null;
let fuzzSeeds = null;
let skipGates = false;
let skipBoundary = false;

for (let i = 0; i < argv.length; i++) {
  const a = argv[i];
  if (a === "--contract" && i + 1 < argv.length) {
    contractFilter = argv[++i];
  } else if (a === "--pkg" && i + 1 < argv.length) {
    pkgArg = argv[++i];
  } else if (a === "--fuzz-seeds" && i + 1 < argv.length) {
    fuzzSeeds = argv[++i];
  } else if (a === "--skip-gates") {
    skipGates = true;
  } else if (a === "--skip-boundary") {
    skipBoundary = true;
  } else if (!a.startsWith("--")) {
    repoRoot = a;
  }
}
repoRoot = fs.existsSync(repoRoot) ? fs.realpathSync(repoRoot) : path.resolve(repoRoot);

const CONTRACT_CELLS = [
  // Contract 1 (Core Goal 1: All-scope async lifecycle, mixed return interleaving, freshness vs invalidation decoupling, orphan parking)
  {
    id: "Q06-C1-S1",
    contract: "1",
    desc: "Property-scope async lifecycle (entity & relation host properties), auto task-table DDL with monotonic IDs, Sync/Resolved/Async/Skip interleaving, unchanged-value no-op guard, and downstream sync propagation on SQLite & PG",
  },
  {
    id: "Q06-C1-S2",
    contract: "1",
    desc: "Global-scope async lifecycle (setup skips blind initial compute, dependency mutation triggers async/sync/resolved/skip, whole-table context invalidation, downstream propagation) on SQLite & PG",
  },
  {
    id: "Q06-C1-S3",
    contract: "1",
    desc: "Entity-scope & Relation-scope async lifecycle (setup skips blind initial compute, dependency-driven tasks, async_return replacing/patching derived records & relation links, downstream propagation) on SQLite & PG",
  },
  {
    id: "Q06-C1-S4",
    contract: "1",
    desc: "Freshness-key vs data-context invalidation decoupling (Sync/Resolved incl. equal-value output physically deletes unapplied rows by context regardless of custom freshnessKey; staleBlindWrite no-op; table-global max-ID freshness across records/terminal/orphan rows; stale-task/task-not-success/already-handled/missing-task) on SQLite & PG",
  },
  {
    id: "Q06-C1-S5",
    contract: "1",
    desc: "Orphaned-record parking & 1:1 host link displacement (property task detached on newer task or host delete across dispatch/delete_fact/delete_relation/retention/BT savepoint rollback; handle_async_return returns orphaned-record then already-handled) on SQLite & PG",
  },

  // Contract 2 (Core Goal 2: Real PG concurrent delivery & retryable tx + cleanup_async_tasks retention & anti-resurrection)
  {
    id: "Q06-C2-P1",
    contract: "2",
    desc: "Real PostgreSQL multi-connection concurrent handle_async_return delivery (same-task race -> single applied + already-handled; same-partition old/new task race in both arrival orders -> zero deadlocks, zero stale overwrite, converges to latest)",
  },
  {
    id: "Q06-C2-P2",
    contract: "2",
    desc: "handle_async_return retryable framework transaction (RequireSerializableRetry automatic SERIALIZABLE upgrade & retryable conflict convergence) on SQLite & PG",
  },
  {
    id: "Q06-C2-R1",
    contract: "2",
    desc: "cleanup_async_tasks terminal-only cleanup (applied/skipped), fail-fast typed error on pending/success, anti-stale-resurrection partition skip when any unapplied row exists in partition, and cleanup after delivery across all scopes on SQLite & PG",
  },
  {
    id: "Q06-C2-R2",
    contract: "2",
    desc: "cleanup_async_tasks SERIALIZABLE upgrade on delete-triggered hook & per-table transaction isolation with structured MaintenanceFailed report (single table failure rolls back only that table while continuing remaining tables) on SQLite & PG",
  },

  // Contract 3 (Core Goal 3: Generative fuzz defense, bad-truth qualification & parallel directory hygiene)
  {
    id: "Q06-C3-Z1",
    contract: "3",
    desc: "async_computation_generative_fuzz (mulberry32, >=40 CI / >=150 extended seeds, 30..60 ops/seed over create/update(4 modes+custom freshnessKey)/delete/workerComplete/daemonReturn/daemonReturnRaw/staleBlindWrite/cleanup reconciled step-by-step against independent state-model oracle) on SQLite & real PG",
  },
  {
    id: "Q06-C3-Z2",
    contract: "3",
    desc: "async_computation_generative_fuzz bad-truth sensitivity qualification (5 injected faults: skip-invalidation, wrong-invalidation-scope, stale-apply-allowed, orphan-apply-allowed, cleanup-missing-partition-guard all fail immediately with seed+step on native & js)",
  },
  {
    id: "Q06-C3-Z3",
    contract: "3",
    desc: "Parallel worktree hygiene & runtime backward-compatibility verification (existing RuntimeHook/ComputationHandle/Scheduler contracts unbroken, src/async_computations registered & isolated, zero boundary violations)",
  },
];

const CELL_BY_ID = new Map(CONTRACT_CELLS.map((c) => [c.id, c]));

const env = {
  ...process.env,
  PATH: `${process.env.HOME}/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:${process.env.PATH || ""}`,
  NODE_PATH: path.join(repoRoot, "node_modules"),
};
if (fuzzSeeds !== null) {
  env.AXIOM_ASYNC_FUZZ_SEEDS = String(fuzzSeeds);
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

const tagRe = /\[(Q06-[A-Z0-9-]+)\]/g;
const unknownTags = new Map();
const cellHits = new Map(
  CONTRACT_CELLS.map((c) => [
    c.id,
    { nativeOk: 0, nativeFail: 0, jsOk: 0, jsFail: 0, tests: [] },
  ])
);

function ingest(run, targetKey) {
  for (const t of run.tests) {
    for (const m of t.name.matchAll(tagRe)) {
      const tag = m[1];
      if (!CELL_BY_ID.has(tag)) {
        if (!unknownTags.has(tag)) {
          unknownTags.set(tag, { tag, target: targetKey, testName: t.name, loc: t.loc });
        }
        continue;
      }
      const rec = cellHits.get(tag);
      if (targetKey === "native") {
        if (t.status === "ok") rec.nativeOk += 1;
        else rec.nativeFail += 1;
      } else {
        if (t.status === "ok") rec.jsOk += 1;
        else rec.jsFail += 1;
      }
      rec.tests.push(`${targetKey}:${t.loc}:${t.status}`);
    }
  }
}

ingest(nativeRun, "native");
ingest(jsRun, "js");

const selectedCells =
  contractFilter === "all"
    ? CONTRACT_CELLS
    : CONTRACT_CELLS.filter((c) => c.contract === contractFilter);

const passedCells = [];
const failedCells = [];
const perContract = {
  "1": { passed: 0, failed: 0, total: 5 },
  "2": { passed: 0, failed: 0, total: 4 },
  "3": { passed: 0, failed: 0, total: 3 },
};

for (const cell of CONTRACT_CELLS) {
  const h = cellHits.get(cell.id);
  const ok =
    h.nativeOk > 0 &&
    h.jsOk > 0 &&
    h.nativeOk === h.jsOk &&
    h.nativeFail === 0 &&
    h.jsFail === 0;
  if (ok) {
    perContract[cell.contract].passed += 1;
  } else {
    perContract[cell.contract].failed += 1;
  }
  if (contractFilter === "all" || cell.contract === contractFilter) {
    if (ok) {
      passedCells.push({ id: cell.id, contract: cell.contract, nativeOk: h.nativeOk, jsOk: h.jsOk });
    } else {
      const reasons = [];
      if (h.nativeFail > 0) reasons.push(`NATIVE_FAILED(${h.nativeFail})`);
      if (h.jsFail > 0) reasons.push(`JS_FAILED(${h.jsFail})`);
      if (h.nativeOk === 0) reasons.push("MISSING_NATIVE");
      if (h.jsOk === 0) reasons.push("MISSING_JS");
      if (h.nativeOk > 0 && h.jsOk > 0 && h.nativeOk !== h.jsOk) {
        reasons.push(`TARGET_COUNT_MISMATCH(native=${h.nativeOk},js=${h.jsOk})`);
      }
      failedCells.push({
        id: cell.id,
        contract: cell.contract,
        reasons,
        desc: cell.desc,
      });
    }
  }
}

let gatesExit = 0;
let gatesSummary = null;
if (!skipGates) {
  const gatesScript = path.join(
    path.dirname(new URL(import.meta.url).pathname),
    "check_q06_gates.mjs"
  );
  const gArgs = [gatesScript, repoRoot];
  if (skipBoundary) gArgs.push("--skip-boundary");
  const gProc = spawnSync("node", gArgs, {
    cwd: repoRoot,
    env,
    encoding: "utf8",
  });
  gatesExit = gProc.status ?? 1;
  try {
    const parsed = JSON.parse(gProc.stdout || "{}");
    gatesSummary = {
      passedCount: parsed.passedCount,
      failedCount: parsed.failedCount,
      unknownCount: parsed.unknownCount,
      writeBoundaryViolations: parsed.writeBoundary?.violations ?? [],
      orphanDbsForWorktree: parsed.pgIsolation?.orphanDbsForWorktree ?? [],
      totalAxiomTestDbs: parsed.pgIsolation?.totalAxiomTestDbs ?? null,
    };
  } catch {
    gatesSummary = {
      rawStdout: (gProc.stdout || "").slice(-400),
      rawStderr: (gProc.stderr || "").slice(-400),
    };
  }
}

const totalPassingAllContracts =
  perContract["1"].passed + perContract["2"].passed + perContract["3"].passed;
const unitMsPerCell = Number(
  ((nativeRun.elapsedMs + jsRun.elapsedMs) / selectedCells.length).toFixed(2)
);

const report = {
  repoRoot,
  contractFilter,
  pkgArg,
  fuzzSeeds: fuzzSeeds ? Number(fuzzSeeds) : "default(40)",
  q06ContractCellsPassing: totalPassingAllContracts,
  q06ContractCellsTotal: CONTRACT_CELLS.length,
  perContract,
  selectedCount: selectedCells.length,
  passedCount: passedCells.length,
  failedCount: failedCells.length,
  unknownCount: unknownTags.size,
  unknownTags: [...unknownTags.values()],
  passedCells,
  failedCells,
  nativeRun: {
    exitCode: nativeRun.exitCode,
    total: nativeRun.total,
    passed: nativeRun.passed,
    failed: nativeRun.failed,
    elapsedMs: nativeRun.elapsedMs,
  },
  jsRun: {
    exitCode: jsRun.exitCode,
    total: jsRun.total,
    passed: jsRun.passed,
    failed: jsRun.failed,
    elapsedMs: jsRun.elapsedMs,
  },
  gatesExit,
  gatesSummary,
  unitMsPerCell,
  elapsedMs: Number((performance.now() - t0).toFixed(2)),
};

console.log(JSON.stringify(report, null, 2));

const overallOk =
  nativeRun.exitCode === 0 &&
  jsRun.exitCode === 0 &&
  unknownTags.size === 0 &&
  failedCells.length === 0 &&
  gatesExit === 0;

process.exit(overallOk ? 0 : 1);
