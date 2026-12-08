#!/usr/bin/env node
/**
 * Executable Q-03 contract matrix verifier (Contracts 1, 2, 3) for fluxionlab/axiom.
 *
 * Runs real `moon test -v --target native` and `moon test -v --target js`,
 * parses test results, maps `[Q03-C<n>-<id>]` tags against the authoritative 18-cell
 * Q-03 contract registry, rejects unknown tags as UNKNOWN, and invokes `check_q03_gates.mjs`.
 *
 * Usage:
 *   node docs/axiom-erstorage-views-and-fuzz/reference/check_q03_contracts.mjs [repo_root]
 *     [--contract 1|2|3|all] [--pkg <subpkg>] [--fuzz-seeds <N>] [--skip-gates]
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
  } else if (!a.startsWith("--")) {
    repoRoot = a;
  }
}
repoRoot = fs.existsSync(repoRoot) ? fs.realpathSync(repoRoot) : path.resolve(repoRoot);

const CONTRACT_CELLS = [
  // Contract 1 (Core Goal 1: Relation matrix, 3VL NULL, AttributeQuery/Modifier, Custom PropertyType)
  {
    id: "Q03-C1-R1",
    contract: "1",
    desc: "Complete relation matrix (1:1 peer & reliance, 1:n, n:1, n:n, self-ref, symmetric bidirectional query/delete & reverse-edge dedup) on SQLite & PG",
  },
  {
    id: "Q03-C1-R2",
    contract: "1",
    desc: "Relation attached properties create/read/update, nested create/rebind, multi-hop reliance cascade (incl. cycle termination & deep chain), and fail-fast unknown fields on SQLite & PG",
  },
  {
    id: "Q03-C1-Q1",
    contract: "1",
    desc: "Complete MatchExp & Kleene 3-valued NULL logic (Eq/Ne/Gt/Gte/Lt/Lte/IsNull/IsNotNull/In/NotIn/Like/NotLike/Contains/StartsWith/EndsWith/Between/FieldRef/And/Or/Not) on SQLite & PG",
  },
  {
    id: "Q03-C1-Q2",
    contract: "1",
    desc: "Multi-hop dotted paths & nested RelationMatch / Not(RelationMatch) (incl. relation-property filter, symmetric exist, empty-relation 3VL, zero duplicate root IDs) on SQLite & PG",
  },
  {
    id: "Q03-C1-Q3",
    contract: "1",
    desc: "Multi-level Perceus-safe AttributeQuery tree hydration (2+ hops) & Modifier (limit/offset/multi-column orderBy with explicit cross-dialect NULLS ordering & paginated hydration) on SQLite & PG",
  },
  {
    id: "Q03-C1-P1",
    contract: "1",
    desc: "Per-instance custom PropertyType registry/codec (to_db/from_db/custom match, half-wired rejection, unregistered match fail-fast, roundtrip across write/read/hydrate/events) on SQLite & PG",
  },

  // Contract 2 (Core Goal 2: FilteredEntity/FilteredRelation, MergedEntity/MergedRelation, Downstream Freeze)
  {
    id: "Q03-C2-F1",
    contract: "2",
    desc: "FilteredEntity stateless SQL predicate rewrite, before/after membership diff events (enter/stay/leave), same-batch ledger dedup, and nested FilteredEntity over FilteredEntity on SQLite & PG",
  },
  {
    id: "Q03-C2-F2",
    contract: "2",
    desc: "Cross-entity relation predicate FilteredEntity & FilteredRelation stateless rewrite, nested relation read parity, and membership diff events on SQLite & PG",
  },
  {
    id: "Q03-C2-F3",
    contract: "2",
    desc: "End-to-end Controller + Scheduler cascading reactive Computation (Count over FilteredEntity / FilteredRelation / nested FilteredEntity) converging on SQLite & PG",
  },
  {
    id: "Q03-C2-M1",
    contract: "2",
    desc: "MergedEntity STI (__type discriminator), property conflict fail-fast, unified query, concrete input writes, abstract-name create rejection, __type overwrite & sibling column pollution rejection on SQLite & PG",
  },
  {
    id: "Q03-C2-M2",
    contract: "2",
    desc: "MergedRelation unified query/writes, Filtered* over Merged*, and all 4 mergedWritePathRegressions (unlink preserves host, unified physical ID sequence, combined create payload+__type, cascade physical+view deletes) on SQLite & PG",
  },
  {
    id: "Q03-C2-D1",
    contract: "2",
    desc: "Downstream Q-04/Q-05/Q-06 frozen public interface check (namespaced EventSource/Interaction in core + wasm-gc, Scheduler relation-property target read/write, Controller time-dependent recompute entry, driver.get_env)",
  },

  // Contract 3 (Core Goal 3: Three storage generative/differential fuzz suites + bad-truth qualification)
  {
    id: "Q03-C3-Z1",
    contract: "3",
    desc: "match_semantics_fuzz (mulberry32, >=40 CI / >=150 extended seeds, independent in-memory Kleene 3VL + chained existential oracle) on SQLite & PG",
  },
  {
    id: "Q03-C3-Z2",
    contract: "3",
    desc: "match_semantics_fuzz bad-truth sensitivity verification (corrupted oracle / quantifier bug fails immediately with seed+step)",
  },
  {
    id: "Q03-C3-Z3",
    contract: "3",
    desc: "write_path_structural_fuzz (mulberry32, >=40 CI / >=150 extended seeds, multi-cardinality + cascade + Filtered/Merged structural & event-completeness oracle) on SQLite & PG",
  },
  {
    id: "Q03-C3-Z4",
    contract: "3",
    desc: "write_path_structural_fuzz bad-truth sensitivity verification (injected missing event / broken pairing fails immediately with seed+step)",
  },
  {
    id: "Q03-C3-Z5",
    contract: "3",
    desc: "driver_differential_fuzz (mulberry32, >=40 CI / >=150 extended seeds, ID bijection dual-replay across SQLite and real PG 127.0.0.1:55439 reconciling errors, events, snapshots & queries)",
  },
  {
    id: "Q03-C3-Z6",
    contract: "3",
    desc: "driver_differential_fuzz bad-truth sensitivity verification (injected cross-dialect divergence fails immediately with seed+step)",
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

const tagRe = /\[(Q03-[A-Z0-9-]+)\]/g;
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
let gatesSummary = null;
if (!skipGates) {
  const gatesScript = path.join(
    path.dirname(new URL(import.meta.url).pathname),
    "check_q03_gates.mjs"
  );
  const gProc = spawnSync("node", [gatesScript, repoRoot], {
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
      orphanDbsForWorktree: parsed.pgIsolation?.orphanDbsForWorktree ?? [],
      totalAxiomTestDbs: parsed.pgIsolation?.totalAxiomTestDbs ?? null,
    };
  } catch {
    gatesSummary = { rawStdout: (gProc.stdout || "").slice(-400), rawStderr: (gProc.stderr || "").slice(-400) };
  }
}

const totalPassingAllContracts = perContract["1"].passed + perContract["2"].passed + perContract["3"].passed;
const unitMsPerCell = Number(((nativeRun.elapsedMs + jsRun.elapsedMs) / selectedCells.length).toFixed(2));

const report = {
  repoRoot,
  contractFilter,
  pkgArg,
  fuzzSeeds: fuzzSeeds ? Number(fuzzSeeds) : "default(40)",
  q03ContractCellsPassing: totalPassingAllContracts,
  q03ContractCellsTotal: CONTRACT_CELLS.length,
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
