#!/usr/bin/env node
/**
 * Executable Q-02 contract matrix verifier (Contracts 1, 2, 3) for fluxionlab/axiom.
 *
 * Runs real `moon test -v --target native` and `moon test -v --target js`,
 * parses test results, maps `[Q02-C<n>-<id>]` tags against the authoritative 18-cell
 * Q-02 contract registry, rejects unknown tags as UNKNOWN, and invokes `check_q02_gates.mjs`.
 *
 * Usage:
 *   node docs/axiom-pg-and-transactions/reference/check_q02_contracts.mjs [repo_root] [--contract 1|2|3|all] [--pkg <subpkg>] [--skip-gates]
 */
import path from "node:path";
import fs from "node:fs";
import { spawnSync } from "node:child_process";

const argv = process.argv.slice(2);
let repoRoot = process.cwd();
let contractFilter = "all";
let pkgArg = null;
let skipGates = false;

for (let i = 0; i < argv.length; i++) {
  const a = argv[i];
  if (a === "--contract" && i + 1 < argv.length) {
    contractFilter = argv[++i];
  } else if (a === "--pkg" && i + 1 < argv.length) {
    pkgArg = argv[++i];
  } else if (a === "--skip-gates") {
    skipGates = true;
  } else if (!a.startsWith("--")) {
    repoRoot = a;
  }
}
repoRoot = fs.existsSync(repoRoot) ? fs.realpathSync(repoRoot) : path.resolve(repoRoot);

const CONTRACT_CELLS = [
  // Contract 1 (Core Goal 1: PostgreSQL dual-backend driver, SQLSTATE, pool, concurrency, isolation)
  { id: "Q02-C1-D1", contract: "1", desc: "PostgresDriver::open, multi-connection pool lifecycle, full SqlValue roundtrip (Null/Int64/Float/Text/Bool/Bytes)" },
  { id: "Q02-C1-D2", contract: "1", desc: "PostgreSQL SQLSTATE exact classification (40001/40P01/55P03 -> RetryableConflict, 23505 -> UniqueViolation+constraint, 23502 -> NotNullViolation+column, 23503 -> ForeignKeyViolation)" },
  { id: "Q02-C1-D3", contract: "1", desc: "DriverCapability & TransactionCapability error enforcement across SQLite and PostgreSQL" },
  { id: "Q02-C1-D4", contract: "1", desc: "Single-process multi-task non-blocking lock wait (ON CONFLICT DO NOTHING) across two PG connections without deadlock" },
  { id: "Q02-C1-D5", contract: "1", desc: "Real PostgreSQL SERIALIZABLE write-skew 40001 detection and transaction-bound connection isolation" },
  { id: "Q02-C1-D6", contract: "1", desc: "Isolated axiom_test_<wt_hash>_<seq> database allocation and DROP DATABASE WITH (FORCE) cleanup" },

  // Contract 2 (Core Goal 2: Storage PG dialect, ManagedConstraints, identity vs UniqueConstraint, retention, atomic)
  { id: "Q02-C2-S1", contract: "2", desc: "PostgreSQL SchemaDialect, FK topological DDL ordering, and concurrent-safe sequence ID allocation" },
  { id: "Q02-C2-S2", contract: "2", desc: "ManagedConstraints (unique index, partial unique index with where_clause, NonNullConstraint) on SQLite & PostgreSQL" },
  { id: "Q02-C2-S3", contract: "2", desc: "UniqueConstraint violation rollback vs Entity.identity set-semantic observe (ON CONFLICT (<cols>) DO NOTHING + re-select, no duplicate create event)" },
  { id: "Q02-C2-S4", contract: "2", desc: "Real PostgreSQL two-connection concurrent Entity.identity race (single-controller pool + dual-controller replicas, >=5 rounds) with downstream Count == 1" },
  { id: "Q02-C2-S5", contract: "2", desc: "Entity.retention (Ttl & Cap, batched deletion with injected Clock) and downstream derived computation convergence on SQLite & PostgreSQL" },
  { id: "Q02-C2-S6", contract: "2", desc: "storage.atomic (compare_and_set & increment for record & global state, including real PG multi-connection contention)" },

  // Contract 3 (Core Goal 3: Controller retryable tx, AdmissionSnapshot, idempotency, business tx SAVEPOINT, post_commit & rerun)
  { id: "Q02-C3-R1", contract: "3", desc: "Controller.dispatch configurable isolation (ReadCommitted/Serializable), conflict auto-retry (40001/40P01/55P03/RetryableWriteConflict/RequireSerializableRetry) with zero leaked writes/events, and TransactionRetryExhausted" },
  { id: "Q02-C3-R2", contract: "3", desc: "AdmissionSnapshot record/match locking (PostgreSQL FOR UPDATE) stabilizing admission reads before conditions" },
  { id: "Q02-C3-R3", contract: "3", desc: "Dispatch idempotency protocol (EventSource/Interaction/Custom scopes, Replayed short-circuit skipping side effects, IdempotencyError InFlight/Conflict)" },
  { id: "Q02-C3-R4", contract: "3", desc: "run_in_business_transaction (SAVEPOINT per dispatch attempt, Abort/Continue, deferred post-commit, NestedDispatchError, all 6 BusinessTransactionBoundaryError codes)" },
  { id: "Q02-C3-R5", contract: "3", desc: "Stage separation: in-tx after_dispatch (failure rolls back tx) vs post_commit + RecordMutationSideEffect (failure preserves committed facts and records structured failures)" },
  { id: "Q02-C3-R6", contract: "3", desc: "Idempotent compensation rerun_post_commit & rerun_create_mutation_side_effects plus all PostCommitRerunError validations" },
];

const CELL_BY_ID = new Map(CONTRACT_CELLS.map((c) => [c.id, c]));

const env = {
  ...process.env,
  PATH: `${process.env.HOME}/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:${process.env.PATH || ""}`,
  NODE_PATH: path.join(repoRoot, "node_modules"),
};

function runMoonTest(target) {
  const args = ["test", "-v", "--target", target];
  if (pkgArg) args.push(pkgArg);
  const t0 = performance.now();
  const proc = spawnSync("moon", args, {
    cwd: repoRoot,
    env,
    encoding: "utf8",
    maxBuffer: 32 * 1024 * 1024,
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
    stderrTail: proc.status !== 0 ? combined.slice(-1200) : "",
  };
}

const t0 = performance.now();
const nativeRun = runMoonTest("native");
const jsRun = runMoonTest("js");

const tagRe = /\[(Q02-[A-Z0-9-]+)\]/g;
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
  "1": { passed: 0, failed: 0, total: 6 },
  "2": { passed: 0, failed: 0, total: 6 },
  "3": { passed: 0, failed: 0, total: 6 },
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
let gatesReport = null;
if (!skipGates) {
  const gatesScript = path.join(path.dirname(new URL(import.meta.url).pathname), "check_q02_gates.mjs");
  const gProc = spawnSync("node", [gatesScript, repoRoot], {
    cwd: repoRoot,
    env,
    encoding: "utf8",
  });
  gatesExit = gProc.status ?? 1;
  try {
    gatesReport = JSON.parse(gProc.stdout || "{}");
  } catch {
    gatesReport = { parseError: true, stdout: gProc.stdout, stderr: gProc.stderr };
  }
}

const totalTestsRun = nativeRun.total + jsRun.total;
const elapsedMs = Number((performance.now() - t0).toFixed(2));
const totalContractCellsPassing =
  perContract["1"].passed + perContract["2"].passed + perContract["3"].passed;

const report = {
  repoRoot,
  contractFilter,
  pkgArg,
  q02ContractCellsPassing: totalContractCellsPassing,
  q02ContractCellsTotal: CONTRACT_CELLS.length,
  perContract,
  selectedPassedCount: passedCells.length,
  selectedFailedCount: failedCells.length,
  unknownCount: unknownTags.size,
  unknown: [...unknownTags.values()],
  passedCells,
  failedCells,
  nativeRun: {
    exitCode: nativeRun.exitCode,
    elapsedMs: nativeRun.elapsedMs,
    total: nativeRun.total,
    passed: nativeRun.passed,
    failed: nativeRun.failed,
    msPerTest: nativeRun.total > 0 ? Number((nativeRun.elapsedMs / nativeRun.total).toFixed(2)) : null,
  },
  jsRun: {
    exitCode: jsRun.exitCode,
    elapsedMs: jsRun.elapsedMs,
    total: jsRun.total,
    passed: jsRun.passed,
    failed: jsRun.failed,
    msPerTest: jsRun.total > 0 ? Number((jsRun.elapsedMs / jsRun.total).toFixed(2)) : null,
  },
  gatesExit,
  gatesSummary: gatesReport
    ? {
        discoveredCount: gatesReport.discoveredCount,
        passedCount: gatesReport.passedCount,
        failedCount: gatesReport.failedCount,
        unknownCount: gatesReport.unknownCount,
        medianPkgMs: gatesReport.medianPkgMs,
        pgIsolation: gatesReport.pgIsolation,
      }
    : null,
  totalTestsRun,
  elapsedMs,
};

console.log(JSON.stringify(report, null, 2));

const overallOk =
  nativeRun.exitCode === 0 &&
  jsRun.exitCode === 0 &&
  failedCells.length === 0 &&
  unknownTags.size === 0 &&
  gatesExit === 0;

if (!overallOk) {
  process.exit(1);
}
