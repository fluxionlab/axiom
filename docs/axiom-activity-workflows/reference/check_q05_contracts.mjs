#!/usr/bin/env node
/**
 * Q-05 (axiom-activity-workflows) authoritative 15-cell contract oracle runner.
 *
 * Population (structural authority):
 *   15 fixed contract cells across 3 Core Goals:
 *     Contract 1 (C1): Q05-C1-Z1 .. Q05-C1-Z5 (Arena Graph, Validation, Group & Gateway Semantics)
 *     Contract 2 (C2): Q05-C2-Z1 .. Q05-C2-Z5 (ActivityManager, Admission, Workflows, PG Concurrency CAS)
 *     Contract 3 (C3): Q05-C3-Z1 .. Q05-C3-Z5 (Generative Fuzz, PG Fuzz, 150-seed + Bad-Truth, Gates, Merge-to-Main)
 *
 * Classification rule (unknown-fails-closed):
 *   - Every test-backed cell MUST have >= 1 executed & passing test tagged `[Q05-C<n>-Z<k>]`
 *     in BOTH `--target native` AND `--target js` under `./src/activity`.
 *   - Missing cell (0 tests in native or js) -> `unknown` (FAILED).
 *   - Any executed test tagged `[Q05-...]` whose cell ID is not in the authoritative 15-cell list -> `unknown` (FAILED).
 *   - Any failing test for a cell -> `failed`.
 */
import { execFileSync } from "node:child_process";
import fs from "node:fs";
import path from "node:path";

const TOOLCHAIN_PATH = [
  `${process.env.HOME}/.moon/bin`,
  "/Users/camus/.nvm/versions/node/v26.11.1/bin",
  "/opt/homebrew/opt/libpq/bin",
  "/opt/homebrew/bin",
  process.env.PATH || "",
].join(":");

const AUTHORITATIVE_CELLS = [
  // Contract 1: Arena Declaration, Compilation Validation, Group & Gateway Semantics
  { id: "Q05-C1-Z1", contract: 1, kind: "test", desc: "Arena acyclic constructors, NodeId/SeqId graph & canonical state JSON" },
  { id: "Q05-C1-Z2", contract: 1, kind: "test", desc: "Compile-time fail-fast validation matrix (duplicates, empty group, cross-level transfer, cycles, invalid gateway)" },
  { id: "Q05-C1-Z3", contract: 1, kind: "test", desc: "ActivityGroup semantics (Any pruning, Every join, Race first-end, multi-level nesting, group-as-root)" },
  { id: "Q05-C1-Z4", contract: 1, kind: "test", desc: "Gateway ExclusiveSplit / ExclusiveJoin conditional & default routing semantics" },
  { id: "Q05-C1-Z5", contract: 1, kind: "test", desc: "Gateway ParallelSplit / ParallelJoin fork-join & mixed Group/Gateway nesting" },

  // Contract 2: ActivityManager, Admission Defense, Workflows & Real PG Concurrency CAS
  { id: "Q05-C2-Z1", contract: 2, kind: "test", desc: "ActivityManager schema/eventSource output, Controller::dispatch integration & idempotency replay" },
  { id: "Q05-C2-Z2", contract: 2, kind: "test", desc: "Admission rejection & atomic rollback matrix (missing/unknown/mismatched activityId, drift, unavailable step, userRef/role)" },
  { id: "Q05-C2-Z3", contract: 2, kind: "test", desc: "End-to-end multi-role business workflows (friend request, approval, order fulfillment) on SQLite + PG" },
  { id: "Q05-C2-Z4", contract: 2, kind: "test", desc: "stateVersion monotonic increment & stale-version CAS failure rollback" },
  { id: "Q05-C2-Z5", contract: 2, kind: "test", desc: "Real PostgreSQL two-connection concurrent step race CAS & SERIALIZABLE convergence" },

  // Contract 3: Generative Fuzz, Bad-Truth Sensitivity, Gates & Merge-to-Main
  { id: "Q05-C3-Z1", contract: 3, kind: "test", desc: "activity_generative_fuzz deterministic 40-seed SQLite oracle parity (native + js)" },
  { id: "Q05-C3-Z2", contract: 3, kind: "test", desc: "activity_generative_fuzz real PostgreSQL oracle parity (native + js)" },
  { id: "Q05-C3-Z3", contract: 3, kind: "test", desc: "Extended-seed (>=150) fuzz support & bad-truth sensitivity verification" },
  { id: "Q05-C3-Z4", contract: 3, kind: "gate", desc: "Exclusive write boundary, static hygiene, zero .mbti drift & zero PG orphan DBs" },
  { id: "Q05-C3-Z5", contract: 3, kind: "merge", desc: "Merged into origin/main & clean-clone full bash scripts/ci.sh pass" },
];

const CELL_ID_SET = new Set(AUTHORITATIVE_CELLS.map((c) => c.id));

function parseArgs(argv) {
  const opts = {
    repoDir: process.cwd(),
    contract: "all",
    fuzzSeeds: null,
    baseRef: "origin/main",
    selfTestNegative: false,
  };
  let positionalRepoSet = false;
  for (let i = 2; i < argv.length; i++) {
    const arg = argv[i];
    if (arg === "--contract" && i + 1 < argv.length) {
      opts.contract = argv[++i];
    } else if (arg === "--fuzz-seeds" && i + 1 < argv.length) {
      opts.fuzzSeeds = argv[++i];
    } else if (arg === "--base" && i + 1 < argv.length) {
      opts.baseRef = argv[++i];
    } else if (arg === "--self-test-negative") {
      opts.selfTestNegative = true;
    } else if (!arg.startsWith("--") && !positionalRepoSet) {
      opts.repoDir = path.resolve(arg);
      positionalRepoSet = true;
    }
  }
  return opts;
}

function runCmd(cmd, args, cwd, extraEnv = {}) {
  const start = Date.now();
  try {
    const stdout = execFileSync(cmd, args, {
      cwd,
      encoding: "utf8",
      env: { ...process.env, PATH: TOOLCHAIN_PATH, ...extraEnv },
      stdio: ["ignore", "pipe", "pipe"],
      maxBuffer: 64 * 1024 * 1024,
    });
    return { ok: true, code: 0, stdout, stderr: "", durationMs: Date.now() - start };
  } catch (err) {
    return {
      ok: false,
      code: typeof err.status === "number" ? err.status : 1,
      stdout: err.stdout ? String(err.stdout) : "",
      stderr: err.stderr ? String(err.stderr) : String(err.message || err),
      durationMs: Date.now() - start,
    };
  }
}

function parseMoonTestOutput(output) {
  const cellHits = new Map(); // cellId -> { passed: number, failed: number, tests: string[] }
  const unknownTaggedTests = [];
  const lineRe = /^\[[^\]]+\]\s+test\s+([^\s]+)\s+\("([^"]+)"\)\s+(ok|failed.*)$/gm;
  const tagRe = /\[(Q05-[A-Z0-9-]+)\]/g;
  for (const m of output.matchAll(lineRe)) {
    const loc = m[1];
    const name = m[2];
    const isPass = m[3].startsWith("ok");
    for (const tm of name.matchAll(tagRe)) {
      const tag = tm[1];
      if (!CELL_ID_SET.has(tag)) {
        unknownTaggedTests.push({ tag, loc, name });
        continue;
      }
      if (!cellHits.has(tag)) {
        cellHits.set(tag, { passed: 0, failed: 0, tests: [] });
      }
      const entry = cellHits.get(tag);
      if (isPass) entry.passed++;
      else entry.failed++;
      entry.tests.push(`${loc}:${isPass ? "ok" : "failed"}`);
    }
  }
  const summaryRe = /Total tests:\s*(\d+),\s*passed:\s*(\d+),\s*failed:\s*(\d+)/g;
  let totalTests = 0;
  let totalPassed = 0;
  let totalFailed = 0;
  for (const m of output.matchAll(summaryRe)) {
    totalTests += Number(m[1]);
    totalPassed += Number(m[2]);
    totalFailed += Number(m[3]);
  }
  return {
    cellHits,
    unknownTaggedTests,
    totalTests,
    totalPassed,
    totalFailed,
  };
}

function evaluateTestCell(cellId, nativeParsed, jsParsed) {
  const n = nativeParsed.cellHits.get(cellId);
  const j = jsParsed.cellHits.get(cellId);
  if (!n || !j || (n.passed + n.failed) === 0 || (j.passed + j.failed) === 0) {
    return {
      status: "unknown",
      native: n || { passed: 0, failed: 0 },
      js: j || { passed: 0, failed: 0 },
      reason: "missing executed test coverage in native or js target",
    };
  }
  if (n.failed > 0 || j.failed > 0) {
    return {
      status: "failed",
      native: { passed: n.passed, failed: n.failed },
      js: { passed: j.passed, failed: j.failed },
      reason: "one or more contract tests failed",
    };
  }
  if (n.passed !== j.passed) {
    return {
      status: "failed",
      native: { passed: n.passed, failed: n.failed },
      js: { passed: j.passed, failed: j.failed },
      reason: `native vs js test count divergence (${n.passed} vs ${j.passed})`,
    };
  }
  return {
    status: "passed",
    native: { passed: n.passed, failed: n.failed },
    js: { passed: j.passed, failed: j.failed },
  };
}

function evaluateRunHealth(hasActivityPkg, needsTestRun, nativeRun, jsRun, nativeParsed, jsParsed) {
  if (!needsTestRun) {
    return { healthy: true, reasons: [] };
  }
  const reasons = [];
  if (!hasActivityPkg) {
    reasons.push("src/activity/moon.pkg not present");
    return { healthy: false, reasons };
  }
  if (!nativeRun.ok) {
    reasons.push(`native moon test exited non-zero (code=${nativeRun.code})`);
  }
  if (!jsRun.ok) {
    reasons.push(`js moon test exited non-zero (code=${jsRun.code})`);
  }
  if (nativeParsed.totalFailed > 0) {
    reasons.push(`native moon test reported ${nativeParsed.totalFailed} failed test(s) (including untagged tests)`);
  }
  if (jsParsed.totalFailed > 0) {
    reasons.push(`js moon test reported ${jsParsed.totalFailed} failed test(s) (including untagged tests)`);
  }
  if (nativeParsed.totalTests === 0 || jsParsed.totalTests === 0) {
    reasons.push(`zero tests executed (native=${nativeParsed.totalTests}, js=${jsParsed.totalTests})`);
  }
  return { healthy: reasons.length === 0, reasons };
}

function runNegativeSelfTest() {
  const probes = [];

  // Probe 1: Empty output classifies cell as unknown (never silently passes)
  const emptyNative = parseMoonTestOutput("Total tests: 0, passed: 0, failed: 0\n");
  const emptyJs = parseMoonTestOutput("Total tests: 0, passed: 0, failed: 0\n");
  const r1 = evaluateTestCell("Q05-C1-Z1", emptyNative, emptyJs);
  probes.push({
    name: "neg-missing-cell-is-unknown",
    rejected: r1.status === "unknown",
    result: r1,
  });

  // Probe 2: Native passes but JS missing -> unknown (rejected)
  const natOnly = parseMoonTestOutput(
    '[fluxionlab/axiom] test activity/a_test.mbt:1 ("[Q05-C1-Z1] ok case") ok\nTotal tests: 1, passed: 1, failed: 0\n'
  );
  const r2 = evaluateTestCell("Q05-C1-Z1", natOnly, emptyJs);
  probes.push({
    name: "neg-single-target-missing-js-is-unknown",
    rejected: r2.status === "unknown",
    result: r2,
  });

  // Probe 3: JS fails -> failed (rejected)
  const jsFail = parseMoonTestOutput(
    '[fluxionlab/axiom] test activity/a_test.mbt:1 ("[Q05-C1-Z1] bad case") failed: assertion\nTotal tests: 1, passed: 0, failed: 1\n'
  );
  const r3 = evaluateTestCell("Q05-C1-Z1", natOnly, jsFail);
  probes.push({
    name: "neg-target-failure-is-failed",
    rejected: r3.status === "failed",
    result: r3,
  });

  // Probe 4: Native has 2 tests, JS only 1 -> parity mismatch failed (rejected)
  const natTwo = parseMoonTestOutput(
    '[fluxionlab/axiom] test activity/a_test.mbt:1 ("[Q05-C1-Z1] case 1") ok\n' +
    '[fluxionlab/axiom] test activity/a_test.mbt:10 ("[Q05-C1-Z1] case 2") ok\n' +
    'Total tests: 2, passed: 2, failed: 0\n'
  );
  const jsOne = parseMoonTestOutput(
    '[fluxionlab/axiom] test activity/a_test.mbt:1 ("[Q05-C1-Z1] case 1") ok\n' +
    'Total tests: 1, passed: 1, failed: 0\n'
  );
  const r4 = evaluateTestCell("Q05-C1-Z1", natTwo, jsOne);
  probes.push({
    name: "neg-native-js-count-divergence-rejected",
    rejected: r4.status === "failed",
    result: r4,
  });

  // Probe 5: Unknown tag outside authoritative 15-cell registry -> detected in unknownTaggedTests
  const unkTag = parseMoonTestOutput(
    '[fluxionlab/axiom] test activity/a_test.mbt:1 ("[Q05-C9-Z99] rogue tag") ok\nTotal tests: 1, passed: 1, failed: 0\n'
  );
  probes.push({
    name: "neg-unknown-tag-detected",
    rejected: unkTag.unknownTaggedTests.length === 1 && unkTag.unknownTaggedTests[0].tag === "Q05-C9-Z99",
    result: unkTag.unknownTaggedTests,
  });

  // Probe 6: Untagged test failure with all tagged cells ok -> runHealth rejects!
  const untaggedFail = parseMoonTestOutput(
    '[fluxionlab/axiom] test activity/a_test.mbt:1 ("[Q05-C1-Z1] ok case") ok\n' +
    '[fluxionlab/axiom] test activity/a_test.mbt:20 ("untagged helper regression") failed: panic\n' +
    'Total tests: 2, passed: 1, failed: 1\n'
  );
  const r6 = evaluateRunHealth(
    true,
    true,
    { ok: true, code: 0 },
    { ok: false, code: 2 },
    natOnly,
    untaggedFail
  );
  probes.push({
    name: "neg-untagged-test-failure-rejected",
    rejected: !r6.healthy && r6.reasons.some((s) => s.includes("untagged")),
    result: r6,
  });

  // Probe 7: Non-zero exit code from moon test even with 0 failed tags -> runHealth rejects!
  const r7 = evaluateRunHealth(
    true,
    true,
    { ok: false, code: 1 },
    { ok: true, code: 0 },
    natOnly,
    jsOne
  );
  probes.push({
    name: "neg-nonzero-process-exit-rejected",
    rejected: !r7.healthy && r7.reasons.some((s) => s.includes("exited non-zero")),
    result: r7,
  });

  // Probe 8: Positive sanity — both native and js pass with matching counts & healthy runs -> passed
  const r8Cell = evaluateTestCell("Q05-C1-Z1", natOnly, jsOne);
  const r8Health = evaluateRunHealth(
    true,
    true,
    { ok: true, code: 0 },
    { ok: true, code: 0 },
    natOnly,
    jsOne
  );
  probes.push({
    name: "pos-both-targets-pass-parity-and-health",
    rejected: r8Cell.status === "passed" && r8Health.healthy,
    result: { cell: r8Cell, health: r8Health },
  });

  const allPassed = probes.every((p) => p.rejected);
  console.log(JSON.stringify({ mode: "self-test-negative", allPassed, probes }, null, 2));
  process.exit(allPassed ? 0 : 2);
}

function main() {
  const opts = parseArgs(process.argv);
  if (opts.selfTestNegative) {
    runNegativeSelfTest();
    return;
  }

  const selectedCells =
    opts.contract === "all"
      ? AUTHORITATIVE_CELLS
      : AUTHORITATIVE_CELLS.filter((c) => String(c.contract) === String(opts.contract));

  if (selectedCells.length === 0) {
    console.error(`Unknown --contract value: ${opts.contract}`);
    process.exit(2);
  }

  const activityPkg = path.join(opts.repoDir, "src/activity/moon.pkg");
  const hasActivityPkg = fs.existsSync(activityPkg);

  const extraEnv = {};
  if (opts.fuzzSeeds) {
    extraEnv.AXIOM_ACTIVITY_FUZZ_SEEDS = String(opts.fuzzSeeds);
  }

  let nativeRun = { ok: false, code: -1, stdout: "", stderr: "src/activity/moon.pkg not present", durationMs: 0 };
  let jsRun = { ok: false, code: -1, stdout: "", stderr: "src/activity/moon.pkg not present", durationMs: 0 };
  let nativeParsed = parseMoonTestOutput("");
  let jsParsed = parseMoonTestOutput("");

  if (hasActivityPkg && selectedCells.some((c) => c.kind === "test")) {
    nativeRun = runCmd("moon", ["test", "-v", "--target", "native", "./src/activity"], opts.repoDir, extraEnv);
    nativeParsed = parseMoonTestOutput(nativeRun.stdout + "\n" + nativeRun.stderr);

    jsRun = runCmd("moon", ["test", "-v", "--target", "js", "./src/activity"], opts.repoDir, {
      ...extraEnv,
      NODE_PATH: path.join(opts.repoDir, "node_modules"),
    });
    jsParsed = parseMoonTestOutput(jsRun.stdout + "\n" + jsRun.stderr);
  }

  const cellResults = [];
  for (const cell of selectedCells) {
    if (cell.kind === "test") {
      const ev = evaluateTestCell(cell.id, nativeParsed, jsParsed);
      cellResults.push({ id: cell.id, contract: cell.contract, desc: cell.desc, ...ev });
    } else if (cell.kind === "gate") {
      const gateScript = path.join(opts.repoDir, "docs/axiom-activity-workflows/reference/check_q05_gates.mjs");
      if (!fs.existsSync(gateScript)) {
        cellResults.push({ id: cell.id, contract: cell.contract, desc: cell.desc, status: "unknown", reason: "check_q05_gates.mjs missing" });
      } else {
        const gRes = runCmd("node", [gateScript, opts.repoDir, "--base", opts.baseRef], opts.repoDir);
        cellResults.push({
          id: cell.id,
          contract: cell.contract,
          desc: cell.desc,
          status: gRes.ok ? "passed" : "failed",
          durationMs: gRes.durationMs,
        });
      }
    } else if (cell.kind === "merge") {
      // Check whether HEAD's src/activity code is already merged into origin/main
      const fetchRes = runCmd("git", ["fetch", "origin"], opts.repoDir);
      const ancRes = runCmd("git", ["merge-base", "--is-ancestor", "HEAD", "origin/main"], opts.repoDir);
      const hasPkgOnMain = runCmd("git", ["cat-file", "-e", "origin/main:src/activity/moon.pkg"], opts.repoDir);
      const merged = fetchRes.ok && ancRes.ok && hasPkgOnMain.ok;
      cellResults.push({
        id: cell.id,
        contract: cell.contract,
        desc: cell.desc,
        status: merged ? "passed" : "unknown",
        reason: merged ? "HEAD is merged into origin/main with src/activity/moon.pkg" : "not yet merged into origin/main",
      });
    }
  }

  const unknownTags = [...nativeParsed.unknownTaggedTests, ...jsParsed.unknownTaggedTests];
  const needsTestRun = selectedCells.some((c) => c.kind === "test");
  const runHealth = evaluateRunHealth(
    hasActivityPkg,
    needsTestRun,
    nativeRun,
    jsRun,
    nativeParsed,
    jsParsed
  );
  const passedCount = cellResults.filter((c) => c.status === "passed").length;
  const failedCount = cellResults.filter((c) => c.status === "failed").length;
  const unknownCount = cellResults.filter((c) => c.status === "unknown").length + unknownTags.length;

  const summary = {
    repoDir: opts.repoDir,
    contractFilter: opts.contract,
    fuzzSeeds: opts.fuzzSeeds || "default(40)",
    hasActivityPkg,
    runHealth,
    totalCells: cellResults.length,
    passedCount,
    failedCount,
    unknownCount,
    nativeTestRun: {
      ok: nativeRun.ok,
      code: nativeRun.code,
      durationMs: nativeRun.durationMs,
      totalTests: nativeParsed.totalTests,
      totalPassed: nativeParsed.totalPassed,
      totalFailed: nativeParsed.totalFailed,
    },
    jsTestRun: {
      ok: jsRun.ok,
      code: jsRun.code,
      durationMs: jsRun.durationMs,
      totalTests: jsParsed.totalTests,
      totalPassed: jsParsed.totalPassed,
      totalFailed: jsParsed.totalFailed,
    },
    unknownTaggedTests: unknownTags,
    cells: cellResults,
  };

  console.log(JSON.stringify(summary, null, 2));
  process.exit(failedCount === 0 && unknownCount === 0 && runHealth.healthy ? 0 : 1);
}

main();
