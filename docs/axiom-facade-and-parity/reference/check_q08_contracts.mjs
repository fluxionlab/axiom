#!/usr/bin/env node
/**
 * Q-08 (axiom-facade-and-parity) executable contract runner across Core Goals 1, 2, 3.
 *
 * Usage:
 *   node docs/axiom-facade-and-parity/reference/check_q08_contracts.mjs [repo_dir]
 *       [--contract all|1|2|3] [--taboo-seeds N] [--perceus-curve 200,600,1200] [--skip-ci] [--json]
 *
 * Contract Cells (12 total):
 *   Contract 1 (Core Goal 1 - Facade & .mbti Hygiene):
 *     [Q08-C1-F1] Top-level @axiom facade 8-subpackage blackbox parity test (native & js)
 *     [Q08-C1-F2] Full-repo .mbti hygiene & facade coverage gates (G1, G3, G4)
 *     [Q08-C1-F3] Multi-target --deny-warn, src/core wasm-gc, and FFI/Perceus static gate (G2, G5)
 *   Contract 2 (Core Goal 2 - Declaration Taboo Matrix & Fuzz):
 *     [Q08-C2-T1] Core declaration guard unit matrix (native, js, wasm-gc ./src/core)
 *     [Q08-C2-T2] declaration_taboo_fuzz random surrounding-schema taboo + legal twins (native & js)
 *     [Q08-C2-T3] declaration_taboo_fuzz bad-truth sensitivity self-check (native & js)
 *     [Q08-C2-T4] Compile-time unrepresentable taboo registry & type-signature audit (native & js)
 *   Contract 3 (Core Goal 3 - Full-Stack 4-Quadrant E2E, Perceus Stress & Executable README):
 *     [Q08-C3-E1] Full-stack 8-subsystem E2E via @axiom facade on SQLite (native & js)
 *     [Q08-C3-E2] Full-stack 8-subsystem E2E via @axiom facade on PostgreSQL + 4-quadrant parity (native & js)
 *     [Q08-C3-P1] Native Perceus stress test + multi-point RSS scaling curve (bounded slope, 0 linear leak)
 *     [Q08-C3-R1] Executable README.mbt.md mbt check blocks discovered & passing on native & js (G6 + run)
 *     [Q08-C3-CI] Full workspace CI gate `bash scripts/ci.sh` + PG zero-orphan isolation (G7)
 */

import fs from "node:fs";
import path from "node:path";
import { spawnSync } from "node:child_process";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const GATES_SCRIPT = path.join(__dirname, "check_q08_gates.mjs");

const TOOLCHAIN_PATH = [
  `${process.env.HOME}/.moon/bin`,
  "/Users/camus/.nvm/versions/node/v26.11.1/bin",
  "/opt/homebrew/opt/libpq/bin",
  "/opt/homebrew/bin",
  process.env.PATH || "",
].join(":");

const BASE_ENV = {
  ...process.env,
  PATH: TOOLCHAIN_PATH,
  AXIOM_PG_HOST: process.env.AXIOM_PG_HOST || "127.0.0.1",
  AXIOM_PG_PORT: process.env.AXIOM_PG_PORT || "55439",
  AXIOM_PG_USER: process.env.AXIOM_PG_USER || "axiom",
  AXIOM_PG_PASSWORD: process.env.AXIOM_PG_PASSWORD || "axiom",
  AXIOM_PG_DB: process.env.AXIOM_PG_DB || "axiom_default",
};
BASE_ENV.AXIOM_PG_URL =
  process.env.AXIOM_PG_URL ||
  `postgresql://${BASE_ENV.AXIOM_PG_USER}:${BASE_ENV.AXIOM_PG_PASSWORD}@${BASE_ENV.AXIOM_PG_HOST}:${BASE_ENV.AXIOM_PG_PORT}/${BASE_ENV.AXIOM_PG_DB}`;

function runCmd(cmd, args, cwd, extraEnv = {}) {
  const start = Date.now();
  const res = spawnSync(cmd, args, {
    cwd,
    env: { ...BASE_ENV, NODE_PATH: path.join(cwd, "node_modules"), ...extraEnv },
    encoding: "utf8",
    maxBuffer: 64 * 1024 * 1024,
  });
  return {
    status: res.status ?? -1,
    stdout: res.stdout || "",
    stderr: res.stderr || "",
    durationMs: Date.now() - start,
  };
}

function parsePassedCount(output) {
  const m = output.match(/Total tests:\s*(\d+),\s*passed:\s*(\d+),\s*failed:\s*(\d+)/);
  if (!m) return null;
  return { total: Number(m[1]), passed: Number(m[2]), failed: Number(m[3]) };
}

function runTaggedMoonTest(repoDir, tag, pkg, targets, extraEnv = {}) {
  const t0 = Date.now();
  const details = [];
  for (const target of targets) {
    const args = ["test", "--target", target];
    if (pkg) args.push(pkg);
    args.push("-f", `*${tag}*`);
    const r = runCmd("moon", args, repoDir, extraEnv);
    const parsed = parsePassedCount(`${r.stdout}\n${r.stderr}`);
    if (r.status !== 0) {
      return {
        status: "FAIL",
        durationMs: Date.now() - t0,
        detail: `${target} failed (exit ${r.status}): ${(r.stderr || r.stdout).slice(-600)}`,
      };
    }
    if (!parsed || parsed.total === 0) {
      return {
        status: "UNKNOWN",
        durationMs: Date.now() - t0,
        detail: `${target} matched 0 tests for filter *${tag}* (missing contract test cell)`,
      };
    }
    if (parsed.failed > 0 || parsed.passed !== parsed.total) {
      return {
        status: "FAIL",
        durationMs: Date.now() - t0,
        detail: `${target} reported passed=${parsed.passed}/${parsed.total}, failed=${parsed.failed}`,
      };
    }
    details.push(`${target}:${parsed.passed}/${parsed.total}(${r.durationMs}ms)`);
  }
  return {
    status: "PASS",
    durationMs: Date.now() - t0,
    detail: details.join(", "),
  };
}

function parseTimeLRssBytes(stderr) {
  const maxRss = stderr.match(/^\s*(\d+)\s+maximum resident set size/m);
  const peakFootprint = stderr.match(/^\s*(\d+)\s+peak memory footprint/m);
  return {
    maxRssBytes: maxRss ? Number(maxRss[1]) : null,
    peakFootprintBytes: peakFootprint ? Number(peakFootprint[1]) : null,
  };
}

function runPerceusCell(repoDir, curve) {
  const t0 = Date.now();
  // 1. Verify tagged test exists in outline for ./src
  const outline = runCmd("moon", ["test", "--target", "native", "--outline", "./src"], repoDir);
  if (outline.status !== 0) {
    return {
      status: "FAIL",
      durationMs: Date.now() - t0,
      detail: `moon test --outline failed: ${outline.stderr || outline.stdout}`,
    };
  }
  const line = outline.stdout.split("\n").find((l) => l.includes("Q08-C3-P1"));
  if (!line) {
    return {
      status: "UNKNOWN",
      durationMs: Date.now() - t0,
      detail: "No test matching Q08-C3-P1 found in ./src outline",
    };
  }
  const m = line.match(/\b([a-zA-Z0-9_]+\.mbt):\d+\s+index=(\d+)/);
  if (!m) {
    return {
      status: "UNKNOWN",
      durationMs: Date.now() - t0,
      detail: `Could not parse file/index from outline line: ${line}`,
    };
  }
  const testFile = m[1];
  const testIndex = Number(m[2]);

  // 2. Build native blackbox test binary
  const build = runCmd("moon", ["test", "--target", "native", "--build-only", "./src"], repoDir);
  if (build.status !== 0) {
    return {
      status: "FAIL",
      durationMs: Date.now() - t0,
      detail: `native --build-only failed: ${build.stderr || build.stdout}`,
    };
  }
  const exePath = path.join(repoDir, "_build/native/debug/test/axiom.blackbox_test.exe");
  if (!fs.existsSync(exePath)) {
    return {
      status: "UNKNOWN",
      durationMs: Date.now() - t0,
      detail: `Native test executable not found at ${exePath}`,
    };
  }

  // 3. Measure RSS across the multi-point iteration curve using /usr/bin/time -l
  const samples = [];
  for (const iters of curve) {
    const r = runCmd(
      "/usr/bin/time",
      ["-l", exePath, `${testFile}:${testIndex}-${testIndex + 1}`],
      repoDir,
      { AXIOM_PERCEUS_ITERS: String(iters) }
    );
    if (r.status !== 0 || !r.stdout.includes('"message":""')) {
      return {
        status: "FAIL",
        durationMs: Date.now() - t0,
        detail: `Perceus stress test failed at AXIOM_PERCEUS_ITERS=${iters}: ${r.stdout.slice(-400)} ${r.stderr.slice(-400)}`,
      };
    }
    const mem = parseTimeLRssBytes(r.stderr);
    if (mem.maxRssBytes === null) {
      return {
        status: "UNKNOWN",
        durationMs: Date.now() - t0,
        detail: `Could not parse maximum resident set size from /usr/bin/time -l`,
      };
    }
    samples.push({ iters, ...mem, durationMs: r.durationMs });
  }

  // Evaluate steady-state growth rate between first and last curve points.
  // A genuine Perceus RC cycle leaking Controller + ActivityCall + Schema per iteration
  // leaks tens of KB per iteration (> 20 KB/iter); a cycle-free run stays flat (< 4 KB/iter
  // amortized and < 8 MiB total delta from min to max curve point).
  const first = samples[0];
  const last = samples[samples.length - 1];
  const deltaIters = Math.max(1, last.iters - first.iters);
  const deltaRssBytes = last.maxRssBytes - first.maxRssBytes;
  const bytesPerIter = deltaRssBytes / deltaIters;
  const MAX_BYTES_PER_ITER = 4096;
  const MAX_TOTAL_DELTA_BYTES = 8 * 1024 * 1024;
  const bounded = bytesPerIter <= MAX_BYTES_PER_ITER && deltaRssBytes <= MAX_TOTAL_DELTA_BYTES;

  return {
    status: bounded ? "PASS" : "FAIL",
    durationMs: Date.now() - t0,
    samples,
    deltaRssBytes,
    bytesPerIter: Math.round(bytesPerIter),
    detail: bounded
      ? `RSS bounded across ${curve.join("/")} iters: first=${first.maxRssBytes}B, last=${last.maxRssBytes}B, slope=${Math.round(bytesPerIter)}B/iter (limit ${MAX_BYTES_PER_ITER}B/iter)`
      : `RSS growth exceeded threshold: first=${first.maxRssBytes}B, last=${last.maxRssBytes}B, delta=${deltaRssBytes}B, slope=${Math.round(bytesPerIter)}B/iter`,
  };
}

function runReadmeCell(repoDir, gateMap) {
  const t0 = Date.now();
  const g6 = gateMap["G6"];
  if (!g6 || g6.status !== "PASS") {
    return {
      status: g6 ? g6.status : "UNKNOWN",
      durationMs: Date.now() - t0,
      detail: `Gate G6 not PASS: ${g6 ? g6.detail : "missing G6"}`,
    };
  }
  // Execute README.mbt.md tests on both native and js
  const results = [];
  for (const target of ["native", "js"]) {
    const r = runCmd("moon", ["test", "--target", target, "./src/README.mbt.md"], repoDir);
    const parsed = parsePassedCount(`${r.stdout}\n${r.stderr}`);
    if (r.status !== 0) {
      return {
        status: "FAIL",
        durationMs: Date.now() - t0,
        detail: `README.mbt.md failed on ${target}: ${(r.stderr || r.stdout).slice(-500)}`,
      };
    }
    if (!parsed || parsed.total !== g6.declaredTestsInFences || parsed.passed !== parsed.total) {
      return {
        status: !parsed || parsed.total === 0 ? "UNKNOWN" : "FAIL",
        durationMs: Date.now() - t0,
        detail: `README.mbt.md ${target} count mismatch: expected ${g6.declaredTestsInFences}, got ${JSON.stringify(parsed)}`,
      };
    }
    results.push(`${target}:${parsed.passed}/${parsed.total}(${r.durationMs}ms)`);
  }
  return {
    status: "PASS",
    durationMs: Date.now() - t0,
    detail: results.join(", "),
  };
}

function main() {
  const args = process.argv.slice(2);
  let repoDir = process.cwd();
  let contractFilter = "all";
  let tabooSeeds = null;
  let perceusCurve = [200, 600, 1200];
  let skipCi = false;
  let jsonOut = false;

  for (let i = 0; i < args.length; i++) {
    const a = args[i];
    if (a === "--contract" && i + 1 < args.length) contractFilter = args[++i];
    else if (a === "--taboo-seeds" && i + 1 < args.length) tabooSeeds = Number(args[++i]);
    else if (a === "--perceus-curve" && i + 1 < args.length) {
      perceusCurve = args[++i].split(",").map(Number).filter((n) => n > 0);
    } else if (a === "--skip-ci") skipCi = true;
    else if (a === "--json") jsonOut = true;
    else if (!a.startsWith("-")) repoDir = path.resolve(a);
  }

  // Run structural gates once to feed G1..G7 into contract cells
  const gatesRun = runCmd("node", [GATES_SCRIPT, repoDir, "--json"], repoDir);
  let gateSummary = null;
  const gateMap = {};
  try {
    gateSummary = JSON.parse(gatesRun.stdout);
    for (const r of gateSummary.results || []) gateMap[r.id] = r;
  } catch {
    // handle parse failure as unknown
  }

  const cells = [];
  const want = (c) => contractFilter === "all" || contractFilter === String(c);

  if (want(1)) {
    cells.push({
      contract: 1,
      id: "Q08-C1-F1",
      name: "Top-level @axiom facade 8-subpackage blackbox test (native & js)",
      ...runTaggedMoonTest(repoDir, "Q08-C1-F1", "./src", ["native", "js"]),
    });

    const g134 = ["G1", "G3", "G4"].map((k) => gateMap[k]);
    const st134 = g134.some((g) => !g || g.status === "UNKNOWN")
      ? "UNKNOWN"
      : g134.every((g) => g.status === "PASS")
        ? "PASS"
        : "FAIL";
    cells.push({
      contract: 1,
      id: "Q08-C1-F2",
      name: "Full-repo .mbti hygiene & facade coverage gates (G1, G3, G4)",
      status: st134,
      durationMs: g134.reduce((a, g) => a + (g?.durationMs || 0), 0),
      detail: g134.map((g, i) => `${["G1", "G3", "G4"][i]}=${g ? g.status : "MISSING"}(${g ? g.detail : ""})`).join(" | "),
    });

    const g25 = ["G2", "G5"].map((k) => gateMap[k]);
    const st25 = g25.some((g) => !g || g.status === "UNKNOWN")
      ? "UNKNOWN"
      : g25.every((g) => g.status === "PASS")
        ? "PASS"
        : "FAIL";
    cells.push({
      contract: 1,
      id: "Q08-C1-F3",
      name: "Multi-target --deny-warn, src/core wasm-gc, and FFI/Perceus static gate (G2, G5)",
      status: st25,
      durationMs: g25.reduce((a, g) => a + (g?.durationMs || 0), 0),
      detail: g25.map((g, i) => `${["G2", "G5"][i]}=${g ? g.status : "MISSING"}(${g ? g.detail : ""})`).join(" | "),
    });
  }

  if (want(2)) {
    const tabooEnv = tabooSeeds ? { AXIOM_TABOO_SEEDS: String(tabooSeeds) } : {};
    cells.push({
      contract: 2,
      id: "Q08-C2-T1",
      name: "Core declaration guard unit matrix (native, js, wasm-gc ./src/core)",
      ...runTaggedMoonTest(repoDir, "Q08-C2-T1", "./src/core", ["native", "js", "wasm-gc"]),
    });
    cells.push({
      contract: 2,
      id: "Q08-C2-T2",
      name: `declaration_taboo_fuzz surrounding-schema taboo + legal twins (native & js${tabooSeeds ? `, seeds=${tabooSeeds}` : ""})`,
      ...runTaggedMoonTest(repoDir, "Q08-C2-T2", "./src", ["native", "js"], tabooEnv),
    });
    cells.push({
      contract: 2,
      id: "Q08-C2-T3",
      name: "declaration_taboo_fuzz bad-truth sensitivity self-check (native & js)",
      ...runTaggedMoonTest(repoDir, "Q08-C2-T3", "./src", ["native", "js"]),
    });
    cells.push({
      contract: 2,
      id: "Q08-C2-T4",
      name: "Compile-time unrepresentable taboo registry & type-signature audit (native & js)",
      ...runTaggedMoonTest(repoDir, "Q08-C2-T4", "./src", ["native", "js"]),
    });
  }

  if (want(3)) {
    cells.push({
      contract: 3,
      id: "Q08-C3-E1",
      name: "Full-stack 8-subsystem E2E via @axiom facade on SQLite (native & js)",
      ...runTaggedMoonTest(repoDir, "Q08-C3-E1", "./src", ["native", "js"]),
    });
    cells.push({
      contract: 3,
      id: "Q08-C3-E2",
      name: "Full-stack 8-subsystem E2E via @axiom facade on PostgreSQL + 4-quadrant parity (native & js)",
      ...runTaggedMoonTest(repoDir, "Q08-C3-E2", "./src", ["native", "js"]),
    });
    cells.push({
      contract: 3,
      id: "Q08-C3-P1",
      name: `Native Perceus stress test + RSS scaling curve (${perceusCurve.join("/")})`,
      ...runPerceusCell(repoDir, perceusCurve),
    });
    cells.push({
      contract: 3,
      id: "Q08-C3-R1",
      name: "Executable README.mbt.md mbt check blocks on native & js (G6 + run)",
      ...runReadmeCell(repoDir, gateMap),
    });
    if (skipCi) {
      cells.push({
        contract: 3,
        id: "Q08-C3-CI",
        name: "Full workspace CI gate bash scripts/ci.sh + PG zero-orphan isolation (G7)",
        status: "SKIPPED",
        durationMs: 0,
        detail: "--skip-ci",
      });
    } else {
      const ciRun = runCmd("bash", ["scripts/ci.sh"], repoDir);
      const postG7 = runCmd("node", [GATES_SCRIPT, repoDir, "--skip-toolchain", "--json"], repoDir);
      let g7Status = "UNKNOWN";
      let g7Detail = "Could not parse post-CI G7";
      try {
        const parsed = JSON.parse(postG7.stdout);
        const g7 = (parsed.results || []).find((r) => r.id === "G7");
        if (g7) {
          g7Status = g7.status;
          g7Detail = g7.detail;
        }
      } catch {}
      const ok = ciRun.status === 0 && g7Status === "PASS";
      cells.push({
        contract: 3,
        id: "Q08-C3-CI",
        name: "Full workspace CI gate bash scripts/ci.sh + PG zero-orphan isolation (G7)",
        status: ok ? "PASS" : g7Status === "UNKNOWN" ? "UNKNOWN" : "FAIL",
        durationMs: ciRun.durationMs + postG7.durationMs,
        detail: ok
          ? `scripts/ci.sh exited 0 (${ciRun.durationMs}ms); G7=${g7Detail}`
          : `scripts/ci.sh exit=${ciRun.status}; G7=${g7Status}(${g7Detail}); tail=${(ciRun.stderr || ciRun.stdout).slice(-400)}`,
      });
    }
  }

  const passCount = cells.filter((c) => c.status === "PASS").length;
  const failCount = cells.filter((c) => c.status === "FAIL").length;
  const unknownCount = cells.filter((c) => c.status === "UNKNOWN").length;
  const skippedCount = cells.filter((c) => c.status === "SKIPPED").length;

  const summary = {
    repoDir,
    contractFilter,
    passCount,
    failCount,
    unknownCount,
    skippedCount,
    totalCells: cells.length,
    cells,
  };

  if (jsonOut) {
    console.log(JSON.stringify(summary, null, 2));
  } else {
    console.log(`=== Q-08 Contracts Report (${repoDir}, filter=${contractFilter}) ===`);
    for (const c of cells) {
      console.log(`[${c.status}] [${c.id}] ${c.name} [${c.durationMs ?? 0}ms] — ${c.detail}`);
    }
    console.log(`Summary: pass=${passCount}/${cells.length}, fail=${failCount}, unknown=${unknownCount}, skipped=${skippedCount}`);
  }

  process.exit(failCount > 0 || unknownCount > 0 ? 1 : 0);
}

main();
