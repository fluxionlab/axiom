#!/usr/bin/env node
/**
 * Q-05 (axiom-activity-workflows) authoritative gate & exclusive-write boundary checker.
 *
 * Checks:
 *  G1: Exclusive write boundary (only src/activity/** and docs/axiom-activity-workflows/**)
 *  G2: Static hygiene on src/activity/** (zero FFI leaks, zero global mutable registries, Perceus arena discipline)
 *  G3: moon fmt --check
 *  G4: moon info (native & js .mbti zero drift)
 *  G5: moon check --deny-warn (--target native & --target js)
 *  G6: Pure FFI-free src/core wasm-gc check & test
 *  G7: Isolated PostgreSQL (127.0.0.1:55439) zero orphan axiom_test_<wt_hash>_* databases
 *
 * Unknown/unrecognized paths or declarations are classified as UNKNOWN and fail closed.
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

function parseArgs(argv) {
  const opts = {
    repoDir: process.cwd(),
    baseRef: "origin/main",
    skipBuild: false,
    selfTestNegative: false,
    json: false,
  };
  let positionalRepoSet = false;
  for (let i = 2; i < argv.length; i++) {
    const arg = argv[i];
    if (arg === "--base" && i + 1 < argv.length) {
      opts.baseRef = argv[++i];
    } else if (arg === "--skip-build") {
      opts.skipBuild = true;
    } else if (arg === "--self-test-negative") {
      opts.selfTestNegative = true;
    } else if (arg === "--json") {
      opts.json = true;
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
      maxBuffer: 32 * 1024 * 1024,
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

const ALLOWED_PATH_PATTERNS = [
  /^src\/activity\//,
  /^docs\/axiom-activity-workflows\//,
];

function classifyChangedPaths(paths) {
  const allowed = [];
  const unknownOrOutOfScope = [];
  for (const raw of paths) {
    const p = raw.trim();
    if (!p) continue;
    if (ALLOWED_PATH_PATTERNS.some((re) => re.test(p))) {
      allowed.push(p);
    } else {
      unknownOrOutOfScope.push(p);
    }
  }
  return { allowed, unknownOrOutOfScope };
}

function collectBranchChangedPaths(repoDir, baseRef) {
  // Use three-dot diff against baseRef so commits already on origin/main (even after merging origin/main)
  // are excluded, leaving strictly changes introduced by this branch relative to baseRef!
  const res = runCmd("git", ["diff", "--name-only", `${baseRef}...HEAD`], repoDir);
  const committed = res.ok
    ? res.stdout.split("\n").map((s) => s.trim()).filter(Boolean)
    : [];
  const statusRes = runCmd("git", ["status", "--porcelain", "--untracked-files=all"], repoDir);
  const working = [];
  if (statusRes.ok) {
    for (const line of statusRes.stdout.split("\n")) {
      if (!line.trim()) continue;
      let p = line.slice(3).trim();
      if (p.includes(" -> ")) p = p.split(" -> ").pop().trim();
      if (p.startsWith('"') && p.endsWith('"')) p = p.slice(1, -1);
      if (p) working.push(p);
    }
  }
  return Array.from(new Set([...committed, ...working])).sort();
}

function checkActivityStaticHygiene(repoDir, syntheticFiles = null) {
  const activityDir = path.join(repoDir, "src/activity");
  const files = [];
  if (syntheticFiles) {
    for (const f of syntheticFiles) files.push(f);
  } else if (fs.existsSync(activityDir)) {
    const walk = (dir) => {
      for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
        const full = path.join(dir, entry.name);
        if (entry.isDirectory()) walk(full);
        else if (entry.name.endsWith(".mbt") || entry.name === "moon.pkg") {
          files.push({
            relPath: path.relative(repoDir, full),
            content: fs.readFileSync(full, "utf8"),
          });
        }
      }
    };
    walk(activityDir);
  }

  const violations = [];
  const scannedFiles = [];

  for (const f of files) {
    scannedFiles.push(f.relPath);
    const isTest = f.relPath.endsWith("_test.mbt") || f.relPath.endsWith("_wbtest.mbt");
    const isPkg = path.basename(f.relPath) === "moon.pkg";
    if (isPkg) {
      if (/"native-stub"|cc-link-flags|fluxionlab\/axiom\/computations|fluxionlab\/axiom\/async_computations|fluxionlab\/axiom\/migration/.test(f.content)) {
        violations.push({
          file: f.relPath,
          rule: "invalid-pkg-dep-or-ffi",
          detail: "src/activity/moon.pkg must not declare FFI stubs or depend on sibling/higher packages",
        });
      }
      continue;
    }

    // Check FFI leakage outside src/driver/
    if (/^\s*(pub\s+)?extern\s+"(c|C|js)"/m.test(f.content)) {
      violations.push({
        file: f.relPath,
        rule: "ffi-leak-outside-driver",
        detail: "extern C/JS FFI declarations are forbidden outside src/driver/",
      });
    }

    // Check forbidden global mutable registries in production files
    if (!isTest) {
      if (/^\s*(pub\s+)?let\s+mut\s+\w*(instance|registry|global|cache|manager|activity)\w*/im.test(f.content)) {
        violations.push({
          file: f.relPath,
          rule: "global-mutable-registry",
          detail: "Top-level mutable global registry/cache is forbidden by pure declarative schema rule",
        });
      }
      // Check Perceus cycle risk: Ref[...] fields inside graph node structs
      const structBlocks = f.content.match(/(?:pub(?:\(all\))?\s+)?struct\s+\w+\s*\{[^}]*\}/gs) || [];
      for (const blk of structBlocks) {
        const nameMatch = blk.match(/struct\s+(\w+)/);
        const sname = nameMatch ? nameMatch[1] : "(unknown)";
        if (/\bRef\s*\[/.test(blk) && /(Node|Graph|Seq|Call|Activity|Gateway|Transfer)/i.test(sname)) {
          violations.push({
            file: f.relPath,
            rule: "perceus-ref-cycle-risk",
            detail: `Graph struct ${sname} contains Ref[...], violating Arena index-based acyclic representation`,
          });
        }
        // Check direct self-referential struct field (e.g. parent : SomeNode? or next : SomeNode?)
        const fieldLines = blk.split("\n").slice(1, -1);
        for (const fl of fieldLines) {
          const m = fl.match(/^\s*(?:priv\s+)?(?:mut\s+)?(\w+)\s*:\s*([^/\n]+)/);
          if (!m) continue;
          const fieldName = m[1];
          const fieldType = m[2].trim();
          if (
            /(Node|Graph|Seq|Call|Gateway|Transfer)/i.test(sname) &&
            new RegExp(`\\b${sname}\\b`).test(fieldType)
          ) {
            violations.push({
              file: f.relPath,
              rule: "perceus-self-ref-node",
              detail: `Graph struct ${sname}.${fieldName} references ${sname} directly instead of Arena NodeId/SeqId`,
            });
          }
        }
      }
    }
  }

  return {
    scannedCount: scannedFiles.length,
    scannedFiles,
    violations,
  };
}

/**
 * Exact 32-bit FNV-1a lowercase hex matching `src/driver/pg_common.mbt:100-112` (`fnv1a32_hex`).
 */
function fnv1a32Hex(input) {
  const bytes = Buffer.from(input, "utf8");
  let h = 0x811c9dc5 >>> 0;
  for (let i = 0; i < bytes.length; i++) {
    h = Math.imul((h ^ bytes[i]) >>> 0, 0x01000193) >>> 0;
  }
  return h.toString(16).padStart(8, "0");
}

function computeWtHash(repoDir) {
  const realDir = fs.realpathSync(repoDir);
  return fnv1a32Hex(realDir);
}

/**
 * Validates that a PostgreSQL test URL explicitly specifies a non-default port != 5432,
 * matching `src/driver/pg_common.mbt:177-235` (`validate_test_pg_url`).
 */
function validatePgUrl(url) {
  if (!url.startsWith("postgresql://") && !url.startsWith("postgres://")) {
    return { ok: false, error: "PostgreSQL URL must start with postgresql:// or postgres://" };
  }
  let parsed;
  try {
    parsed = new URL(url);
  } catch (e) {
    return { ok: false, error: `Invalid PostgreSQL URL: ${e.message}` };
  }
  if (!parsed.port) {
    return {
      ok: false,
      error: "refusing PostgreSQL test URL without explicit non-default port (default port 5432 is forbidden)",
    };
  }
  const portNum = Number(parsed.port);
  if (!Number.isInteger(portNum) || portNum <= 0 || portNum > 65535) {
    return { ok: false, error: `invalid PostgreSQL port: ${parsed.port}` };
  }
  if (portNum === 5432) {
    return {
      ok: false,
      error: "refusing forbidden host PostgreSQL port 5432; use isolated container port 55439",
    };
  }
  return { ok: true, port: portNum };
}

function classifyOrphanDbs(wtHash, allDbs) {
  const prefix = `axiom_test_${wtHash}_`;
  return allDbs.filter((d) => d.startsWith(prefix));
}

function checkPgOrphans(repoDir) {
  const pgUrl =
    process.env.AXIOM_PG_URL ||
    "postgresql://axiom:axiom@127.0.0.1:55439/axiom_default";
  const urlCheck = validatePgUrl(pgUrl);
  if (!urlCheck.ok) {
    return {
      ok: false,
      unknown: false,
      error: urlCheck.error,
      orphanDbsForWorktree: [],
      allAxiomTestDbs: [],
    };
  }
  const res = runCmd(
    "psql",
    [pgUrl, "-Atc", "SELECT datname FROM pg_database WHERE datname LIKE 'axiom_test_%' ORDER BY datname;"],
    repoDir
  );
  if (!res.ok) {
    return {
      ok: false,
      unknown: true,
      error: res.stderr.trim() || res.stdout.trim(),
      orphanDbsForWorktree: [],
      allAxiomTestDbs: [],
    };
  }
  const allDbs = res.stdout.split("\n").map((s) => s.trim()).filter(Boolean);
  const wtHash = computeWtHash(repoDir);
  const ownDbs = classifyOrphanDbs(wtHash, allDbs);
  return {
    ok: ownDbs.length === 0,
    unknown: false,
    wtHash,
    prefix: `axiom_test_${wtHash}_`,
    orphanDbsForWorktree: ownDbs,
    allAxiomTestDbs: allDbs,
  };
}

function runNegativeSelfTest(repoDir) {
  const probes = [];

  // Probe 1: Out-of-scope path must be classified as unknown/out-of-scope and fail
  const p1 = classifyChangedPaths([
    "src/activity/types.mbt",
    "src/runtime/controller.mbt",
  ]);
  const p1Rejected = p1.unknownOrOutOfScope.length === 1 && p1.unknownOrOutOfScope[0] === "src/runtime/controller.mbt";
  probes.push({
    name: "neg-out-of-scope-path",
    expectedRejected: true,
    rejected: p1Rejected,
    detail: p1,
  });

  // Probe 2: Forbidden computations dependency in src/activity/moon.pkg must be rejected (L-01)
  const p2b = checkActivityStaticHygiene(repoDir, [
    { relPath: "src/activity/moon.pkg", content: 'import {\n  "fluxionlab/axiom/computations",\n} for "test"\n' },
  ]);
  const p2bRejected = p2b.violations.some((v) => v.rule === "invalid-pkg-dep-or-ffi");
  probes.push({
    name: "neg-forbidden-computations-dep",
    expectedRejected: true,
    rejected: p2bRejected,
    detail: p2b.violations,
  });

  // Probe 3: FFI leak in src/activity/ must be rejected
  const p2 = checkActivityStaticHygiene(repoDir, [
    { relPath: "src/activity/bad_ffi.mbt", content: 'extern "js" fn leak() -> Int = "() => 1"\n' },
  ]);
  const p2Rejected = p2.violations.some((v) => v.rule === "ffi-leak-outside-driver");
  probes.push({
    name: "neg-ffi-leak",
    expectedRejected: true,
    rejected: p2Rejected,
    detail: p2.violations,
  });

  // Probe 4: Global mutable registry in src/activity/ must be rejected
  const p3 = checkActivityStaticHygiene(repoDir, [
    { relPath: "src/activity/bad_global.mbt", content: "let mut global_activity_instances : Array[String] = []\n" },
  ]);
  const p3Rejected = p3.violations.some((v) => v.rule === "global-mutable-registry");
  probes.push({
    name: "neg-global-mutable-registry",
    expectedRejected: true,
    rejected: p3Rejected,
    detail: p3.violations,
  });

  // Probe 5: Cyclic/self-referential Node struct with Ref must be rejected
  const p4 = checkActivityStaticHygiene(repoDir, [
    { relPath: "src/activity/bad_cycle.mbt", content: "pub struct InteractionNode {\n  next : InteractionNode?\n  parent : Ref[Int]\n}\n" },
  ]);
  const p4Rejected =
    p4.violations.some((v) => v.rule === "perceus-self-ref-node") &&
    p4.violations.some((v) => v.rule === "perceus-ref-cycle-risk");
  probes.push({
    name: "neg-perceus-cycle",
    expectedRejected: true,
    rejected: p4Rejected,
    detail: p4.violations,
  });

  // Probe 6: G7 must reject forbidden host PostgreSQL port 5432
  const p5 = validatePgUrl("postgresql://axiom:axiom@127.0.0.1:5432/axiom_default");
  probes.push({
    name: "neg-pg-port-5432-rejected",
    expectedRejected: true,
    rejected: !p5.ok && p5.error.includes("5432"),
    detail: p5,
  });

  // Probe 7: G7 must reject PostgreSQL URL omitting explicit port
  const p6 = validatePgUrl("postgresql://axiom:axiom@127.0.0.1/axiom_default");
  probes.push({
    name: "neg-pg-missing-port-rejected",
    expectedRejected: true,
    rejected: !p6.ok && p6.error.includes("5432"),
    detail: p6,
  });

  // Probe 8: G7 fnv1a32_hex orphan detection catches non-"activity" suite tag DBs on this worktree
  const wtHash = computeWtHash(repoDir);
  const orphanName = `axiom_test_${wtHash}_customsuite_42_1`;
  const otherWtName = "axiom_test_deadbeef_other_1_1";
  const detected = classifyOrphanDbs(wtHash, [orphanName, otherWtName]);
  probes.push({
    name: "neg-pg-fnv1a-orphan-detected",
    expectedRejected: true,
    rejected: detected.length === 1 && detected[0] === orphanName,
    detail: { wtHash, detected },
  });

  const allPassed = probes.every((p) => p.rejected);
  console.log(JSON.stringify({ mode: "self-test-negative", allPassed, probes }, null, 2));
  process.exit(allPassed ? 0 : 2);
}

function main() {
  const opts = parseArgs(process.argv);
  if (opts.selfTestNegative) {
    runNegativeSelfTest(opts.repoDir);
    return;
  }

  const results = [];
  const addResult = (id, name, status, durationMs, detail) => {
    results.push({ id, name, status, durationMs, detail });
  };

  // G1: Exclusive write boundary
  {
    const t0 = Date.now();
    const changed = collectBranchChangedPaths(opts.repoDir, opts.baseRef);
    const { allowed, unknownOrOutOfScope } = classifyChangedPaths(changed);
    const status = unknownOrOutOfScope.length === 0 ? "passed" : "failed";
    addResult("G1", "exclusive-write-boundary", status, Date.now() - t0, {
      baseRef: opts.baseRef,
      allowedCount: allowed.length,
      unknownOrOutOfScope,
    });
  }

  // G2: Static hygiene on src/activity/**
  {
    const t0 = Date.now();
    const hygiene = checkActivityStaticHygiene(opts.repoDir);
    const status =
      hygiene.scannedCount === 0
        ? "unknown"
        : hygiene.violations.length === 0
        ? "passed"
        : "failed";
    addResult("G2", "activity-static-hygiene", status, Date.now() - t0, hygiene);
  }

  if (!opts.skipBuild) {
    // G3: moon fmt --check
    {
      const r = runCmd("moon", ["fmt", "--check"], opts.repoDir);
      addResult("G3", "moon-fmt-check", r.ok ? "passed" : "failed", r.durationMs, {
        code: r.code,
        stderr: r.ok ? "" : (r.stderr || r.stdout).slice(0, 600),
      });
    }

    // G4: moon info native & js zero drift
    {
      const t0 = Date.now();
      const r1 = runCmd("moon", ["info"], opts.repoDir);
      const st1 = runCmd("git", ["status", "--porcelain", "--", "src/*.mbti", "src/**/*.mbti"], opts.repoDir);
      const r2 = runCmd("moon", ["info", "--target", "js"], opts.repoDir);
      const st2 = runCmd("git", ["status", "--porcelain", "--", "src/*.mbti", "src/**/*.mbti"], opts.repoDir);
      const jsDiverge = /has (diverging|requested) interfaces|^\+\+\+ |^--- /m.test(r2.stdout + "\n" + r2.stderr);
      const ok = r1.ok && r2.ok && !st1.stdout.trim() && !st2.stdout.trim() && !jsDiverge;
      addResult("G4", "mbti-zero-drift", ok ? "passed" : "failed", Date.now() - t0, {
        nativeDirty: st1.stdout.trim(),
        jsDirty: st2.stdout.trim(),
        jsDiverge,
      });
    }

    // G5: moon check --deny-warn native & js
    {
      const t0 = Date.now();
      const rn = runCmd("moon", ["check", "--deny-warn", "--target", "native"], opts.repoDir);
      const rj = runCmd("moon", ["check", "--deny-warn", "--target", "js"], opts.repoDir);
      addResult("G5", "moon-check-deny-warn", rn.ok && rj.ok ? "passed" : "failed", Date.now() - t0, {
        nativeOk: rn.ok,
        jsOk: rj.ok,
        error: (!rn.ok ? rn.stderr || rn.stdout : !rj.ok ? rj.stderr || rj.stdout : "").slice(0, 600),
      });
    }

    // G6: pure src/core wasm-gc
    {
      const t0 = Date.now();
      const rc = runCmd("moon", ["check", "--deny-warn", "--target", "wasm-gc", "./src/core"], opts.repoDir);
      const rt = runCmd("moon", ["test", "--target", "wasm-gc", "./src/core"], opts.repoDir);
      addResult("G6", "core-wasm-gc", rc.ok && rt.ok ? "passed" : "failed", Date.now() - t0, {
        checkOk: rc.ok,
        testOk: rt.ok,
      });
    }
  }

  // G7: PG isolated DB orphan check
  {
    const t0 = Date.now();
    const pg = checkPgOrphans(opts.repoDir);
    const status = pg.unknown ? "unknown" : pg.ok ? "passed" : "failed";
    addResult("G7", "pg-zero-orphan-dbs", status, Date.now() - t0, pg);
  }

  const passedCount = results.filter((r) => r.status === "passed").length;
  const failedCount = results.filter((r) => r.status === "failed").length;
  const unknownCount = results.filter((r) => r.status === "unknown").length;

  const summary = {
    repoDir: opts.repoDir,
    totalGates: results.length,
    passedCount,
    failedCount,
    unknownCount,
    gates: results,
  };

  console.log(JSON.stringify(summary, null, 2));
  process.exit(failedCount === 0 && unknownCount === 0 ? 0 : 1);
}

main();
