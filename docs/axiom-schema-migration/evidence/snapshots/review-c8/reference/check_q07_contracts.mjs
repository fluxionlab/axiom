#!/usr/bin/env node
/**
 * Executable Q-07 contract matrix verifier (Contracts 1, 2, 3) for fluxionlab/axiom.
 *
 * Runs real `moon test -v --target native` and `moon test -v --target js`,
 * parses test results, maps `[Q07-C<n>-<id>]` tags against the authoritative 12-cell
 * Q-07 contract registry, rejects unknown `[Q07-*]` tags as UNKNOWN, and invokes `check_q07_gates.mjs`.
 *
 * Usage:
 *   node docs/axiom-schema-migration/reference/check_q07_contracts.mjs [repo_root]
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
  // Contract 1 (Core Goal 1: Canonical Manifest, Setup Acceptance / Declared Read Compatibility, Two-Phase Diff & Approval Validation)
  {
    id: "Q07-C1-M1",
    contract: "1",
    desc: "Canonical _MigrationManifest_ JSON & deterministic modelHash across all Schema concepts (entities, properties+defaults+custom PropertyType, relations+physical layout, dictionaries, managed constraints, Entity.identity, all 12 sync/async ComputationSpecs incl. StateMachine state-graph topology & ScopedSequence), order-invariance, mutation sensitivity, and generatorVersion guard on SQLite & PG",
  },
  {
    id: "Q07-C1-A1",
    contract: "1",
    desc: "setup acceptance & declared read compatibility (install baseline + mid-install failure guidance, MigrationBaselineError on existing data without manifest, exact idempotent attach, declared-compatible via non-chaining compatibleFrom, explicit accept_model_hashes max-2 & conflict rejection with install/migrate, logical + live catalog SchemaSupersetError across missing table/column, incompatible column type, physical/computed path move, and constraint mismatch) on SQLite & PG",
  },
  {
    id: "Q07-C1-D1",
    contract: "1",
    desc: "Two-phase generate_migration_diff & validate_approved_diff (structural/property/relation/dictionary/constraint/filtered/computation diffs, provisional & final compatibility classification, rejection of missing/stale from/toModelHash, missing decisions, constraint fingerprint drift, and typed blocking errors PhysicalLayoutChangeError / UnrebuildableComputationError / AsyncMigrationComputationError / DestructiveComputedOutputError) on SQLite & PG",
  },
  {
    id: "Q07-C1-D2",
    contract: "1",
    desc: "Specialized diff & approval contracts: computation-takeover (property/entity/relation), empty-fact-record-removal, scoped-sequence-seed & scoped-sequence-no-seed, state-graph-mapping (removed/added/initial state changes), and custom PropertyType extension migration diff & compatibility on SQLite & PG",
  },

  // Contract 2 (Core Goal 2: Dual-Dialect Execution, Constraint Reconciliation, Recomputation, Cascade Destructive Gate & Kill-Resume)
  {
    id: "Q07-C2-E1",
    contract: "2",
    desc: "Dual-dialect structural DDL & managed constraint catalog reconciliation (add entity/join table/column, drop approved empty fact table, add/drop/redefine UniqueConstraint / PartialUnique / Entity.identity / NonNullConstraint with explicit SQLite vs PG dialect modeling, pre-recompute cleanup & post-recompute verification, fresh-install twin equivalence) on SQLite & real PG",
  },
  {
    id: "Q07-C2-E2",
    contract: "2",
    desc: "Online fact default backfill (Literal/NowMs/NamedGenerator), FilteredEntity/FilteredRelation membership diff propagation, topological recomputation of affected computations (aggregations, Transform alignment & value-change filtered-exit propagation, changed/unchanged/state-only decisions, computation type replacement, computation-takeover discard-and-rebuild, ScopedSequence max/replace seeding & no-seed assertion, async completion handler + pre-rebuild unapplied task invalidation) on SQLite & real PG",
  },
  {
    id: "Q07-C2-E3",
    contract: "2",
    desc: "StateMachine state-graph migration execution (state-graph-mapping remapping incl. None->new initial state, persisted __axiom_sm__ + property alignment, event-rebuild handler integration, and persisted-state legality guard failing fast on illegal states across rebuild_state/rebuild_output/state-only) on SQLite & real PG",
  },
  {
    id: "Q07-C2-E4",
    contract: "2",
    desc: "Cascade-aware destructive deletion scope simulation (rolled-back transactional DDL) & runtime bidirectional deletion audit (assert_destructive_scope_allowed / assert_executed_deletions_approved for Transform shrink, _isDeleted_ existing-host cascade deletion, entity/relation takeover; unapproved/mismatched IDs roll back with DestructiveComputedOutputError; newly-created host _isDeleted_ & state-only require zero destructive approval) on SQLite & real PG",
  },
  {
    id: "Q07-C2-K1",
    contract: "2",
    desc: "Phased _MigrationRunState_ & _MigrationOpLog_ fault-injected kill-resume across every phase boundary (pending/schema-applied/computation-applied/constraints-applied/manifest-written), including cross-instance fresh Controller resume on SQLite & real PG converging identically to clean fresh-install & uninterrupted migration",
  },

  // Contract 3 (Core Goal 3: Generative & Destructive Fuzz Suites, Bad-Truth Qualification & Worktree Hygiene)
  {
    id: "Q07-C3-F1",
    contract: "3",
    desc: "migration_generative_fuzz (mulberry32, >=40 CI / >=100 extended seeds via AXIOM_MIGRATION_FUZZ_SEEDS, random multi-entity/multi-relation v1 + live data + additive/structural mutations + two-phase approval + even-seed fault-injected kill-resume, reconciled field-by-field against independent oracle + post-migration incremental write smoke) on SQLite & real PG",
  },
  {
    id: "Q07-C3-F2",
    contract: "3",
    desc: "migration_destructive_fuzz (mulberry32, >=40 CI / >=100 extended seeds via AXIOM_MIGRATION_FUZZ_SEEDS, covering all 11 destructive/change mutation variants incl. Transform shrink & value-change filtered-exit, _isDeleted_ existing/new-host/state-only, empty fact removal, Count changed/unchanged & type-change, takeover, blocked non-empty removal & type change, approval necessity invariant, and even-seed kill-resume) on SQLite & real PG",
  },
  {
    id: "Q07-C3-Q1",
    contract: "3",
    desc: "Bad-truth sensitivity qualification for both migration fuzz oracles (>=6 injected faults all failing immediately with seed+step on native & js) AND parallel worktree hygiene / src/runtime backward-compatibility verification",
  },
];

const CELL_BY_ID = new Map(CONTRACT_CELLS.map((c) => [c.id, c]));

const env = {
  ...process.env,
  PATH: `${process.env.HOME}/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:${process.env.PATH || ""}`,
  NODE_PATH: path.join(repoRoot, "node_modules"),
};
if (fuzzSeeds !== null) {
  env.AXIOM_MIGRATION_FUZZ_SEEDS = String(fuzzSeeds);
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

const tagRe = /\[(Q07-[A-Z0-9-]+)\]/g;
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
  "1": { passed: 0, failed: 0, total: 4 },
  "2": { passed: 0, failed: 0, total: 5 },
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
    "check_q07_gates.mjs"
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
      runtimeMbtiRemoved: parsed.runtimeMbtiCompat?.removedCount ?? 0,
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
  q07ContractCellsPassing: totalPassingAllContracts,
  q07ContractCellsTotal: CONTRACT_CELLS.length,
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
