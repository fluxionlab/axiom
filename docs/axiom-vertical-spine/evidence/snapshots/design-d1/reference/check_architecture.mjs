#!/usr/bin/env node
/**
 * Executable structural architecture contract verifier for fluxionlab/axiom Q-01.
 *
 * Population: all MoonBit packages discovered structurally via moon.pkg files under src/
 * plus the required Q-01 vertical-spine package set.
 * Unknown packages (outside the architecture DAG table) are classified as UNKNOWN and FAIL.
 *
 * Usage:
 *   node docs/axiom-vertical-spine/reference/check_architecture.mjs [repo_root]
 */
import fs from "node:fs";
import path from "node:path";

const repoRoot = path.resolve(process.argv[2] || process.cwd());
const srcRoot = path.join(repoRoot, "src");

const ALLOWED_DAG = new Map([
  ["src/core", new Set()],
  ["src/driver", new Set(["fluxionlab/axiom/core"])],
  ["src/storage", new Set(["fluxionlab/axiom/core", "fluxionlab/axiom/driver"])],
  [
    "src/runtime",
    new Set([
      "fluxionlab/axiom/core",
      "fluxionlab/axiom/driver",
      "fluxionlab/axiom/storage",
    ]),
  ],
  [
    "src/computations",
    new Set([
      "fluxionlab/axiom/core",
      "fluxionlab/axiom/driver",
      "fluxionlab/axiom/storage",
      "fluxionlab/axiom/runtime",
    ]),
  ],
  [
    "src/activity",
    new Set([
      "fluxionlab/axiom/core",
      "fluxionlab/axiom/driver",
      "fluxionlab/axiom/storage",
      "fluxionlab/axiom/runtime",
    ]),
  ],
  [
    "src/async_computations",
    new Set([
      "fluxionlab/axiom/core",
      "fluxionlab/axiom/driver",
      "fluxionlab/axiom/storage",
      "fluxionlab/axiom/runtime",
    ]),
  ],
  [
    "src/migration",
    new Set([
      "fluxionlab/axiom/core",
      "fluxionlab/axiom/driver",
      "fluxionlab/axiom/storage",
      "fluxionlab/axiom/runtime",
      "fluxionlab/axiom/computations",
      "fluxionlab/axiom/async_computations",
    ]),
  ],
  [
    "src",
    new Set([
      "fluxionlab/axiom/core",
      "fluxionlab/axiom/driver",
      "fluxionlab/axiom/storage",
      "fluxionlab/axiom/runtime",
      "fluxionlab/axiom/computations",
      "fluxionlab/axiom/activity",
      "fluxionlab/axiom/async_computations",
      "fluxionlab/axiom/migration",
    ]),
  ],
]);

const REQUIRED_Q01_PKGS = [
  "src/core",
  "src/driver",
  "src/storage",
  "src/runtime",
  "src/computations",
];

function walkMoonPkgs(dir, out = []) {
  if (!fs.existsSync(dir)) return out;
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    if (entry.name.startsWith(".") || entry.name === "_build") continue;
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) {
      walkMoonPkgs(full, out);
    } else if (entry.name === "moon.pkg") {
      const rel = path.relative(repoRoot, path.dirname(full)).replace(/\\/g, "/");
      out.push(rel);
    }
  }
  return out.sort();
}

function stripComments(src) {
  return src
    .replace(/\/\*[\s\S]*?\*\//g, "")
    .replace(/\/\/[^\n]*/g, "");
}

const t0 = performance.now();
const discovered = walkMoonPkgs(srcRoot);
const passed = [];
const failed = [];
const unknown = [];

for (const req of REQUIRED_Q01_PKGS) {
  if (!discovered.includes(req)) {
    failed.push({ member: req, code: "MISSING_REQUIRED_PKG", detail: "Required Q-01 package moon.pkg not found" });
  }
}

for (const pkg of discovered) {
  if (!ALLOWED_DAG.has(pkg)) {
    unknown.push({ member: pkg, code: "UNKNOWN_PKG", detail: "Package not in authoritative DAG table (docs/agent-project-profile.md §4)" });
    continue;
  }
  const pkgIssues = [];
  const pkgFile = path.join(repoRoot, pkg, "moon.pkg");
  const pkgText = stripComments(fs.readFileSync(pkgFile, "utf8"));
  const allowed = ALLOWED_DAG.get(pkg);

  // Check local axiom imports (strip test-only import blocks if needed? No, even test imports should respect DAG except root/integration tests)
  // Actually parse all "fluxionlab/axiom..." strings in non-test import blocks; test imports may import higher layers only in root pkg.
  // For strict DAG: check all non-test import blocks; also forbid reverse imports anywhere in subpackages.
  const importRegex = /"(fluxionlab\/axiom(?:\/[a-z0-9_]+)?)"/g;
  for (const m of pkgText.matchAll(importRegex)) {
    const dep = m[1];
    if (!allowed.has(dep)) {
      pkgIssues.push({ code: "DAG_VIOLATION", detail: `${pkg} imports disallowed ${dep}` });
    }
  }

  // Check native-stub / C-link outside src/driver
  if (pkg !== "src/driver" && (pkgText.includes("native-stub") || pkgText.includes("cc-link-flags"))) {
    pkgIssues.push({ code: "FFI_CONFIG_OUTSIDE_DRIVER", detail: `${pkg}/moon.pkg declares native-stub or cc-link-flags outside src/driver` });
  }

  // Check src/core has no supported_targets restriction excluding wasm-gc
  if (pkg === "src/core" && /supported_targets\s*=/.test(pkgText)) {
    pkgIssues.push({ code: "CORE_TARGET_RESTRICTION", detail: `src/core/moon.pkg must support native, js, and wasm-gc without restricting supported_targets` });
  }

  // Check every non-test .mbt file in pkg
  const dirFull = path.join(repoRoot, pkg);
  const mbtFiles = fs.readdirSync(dirFull).filter((f) => f.endsWith(".mbt")).sort();
  let prodFileCount = 0;
  for (const f of mbtFiles) {
    if (f.endsWith("_test.mbt") || f.endsWith("_wbtest.mbt")) continue;
    prodFileCount += 1;
    const content = fs.readFileSync(path.join(dirFull, f), "utf8");
    const clean = stripComments(content);

    // 1. No extern FFI outside src/driver
    if (pkg !== "src/driver" && /\bextern\s+"(?:C|js|wasm)"/.test(clean)) {
      pkgIssues.push({ code: "EXTERN_OUTSIDE_DRIVER", detail: `${pkg}/${f} contains extern FFI outside src/driver` });
    }

    // 2. No global mutable registries (top-level `let mut`, top-level `Ref::new`, or top-level mutable Map/Array singletons)
    const lines = clean.split("\n");
    for (let i = 0; i < lines.length; i++) {
      const line = lines[i];
      if (/^let\s+mut\b/.test(line)) {
        pkgIssues.push({ code: "GLOBAL_MUTABLE_STATE", detail: `${pkg}/${f}:${i + 1} declares top-level 'let mut'` });
      }
      if (/^(?:pub\s+)?let\s+\w+.*(?:Ref::new|@ref\.new|Map::new|Array::new|\{\s*\}|\[\s*\])/.test(line)) {
        // Allow pure constant arrays/maps only if explicitly not a mutable registry; flag Ref::new unconditionally.
        if (/(?:Ref::new|@ref\.new)/.test(line)) {
          pkgIssues.push({ code: "GLOBAL_REF_SINGLETON", detail: `${pkg}/${f}:${i + 1} declares top-level Ref singleton` });
        }
      }
    }

    // 3. No legacy derive(...) suffix syntax (MoonBit 1.0 uses #derive(...))
    if (/\}\s*derive\s*\(/.test(clean)) {
      pkgIssues.push({ code: "DEPRECATED_DERIVE_SYNTAX", detail: `${pkg}/${f} uses deprecated suffix derive(...)` });
    }

    // 4. Perceus safety heuristic on core/storage/runtime: forbid `Ref[` inside `src/core` declarations
    if (pkg === "src/core" && /\bRef\s*\[/.test(clean)) {
      pkgIssues.push({ code: "CORE_MUTABLE_REF", detail: `${pkg}/${f} uses mutable Ref[...] in immutable core declaration layer` });
    }
  }

  if (prodFileCount === 0) {
    pkgIssues.push({ code: "EMPTY_PACKAGE", detail: `${pkg} has no production .mbt files` });
  }

  // Check pkg.generated.mbti exists for discovered package
  if (!fs.existsSync(path.join(dirFull, "pkg.generated.mbti"))) {
    pkgIssues.push({ code: "MISSING_MBTI", detail: `${pkg}/pkg.generated.mbti missing` });
  }

  if (pkgIssues.length === 0) {
    passed.push(pkg);
  } else {
    for (const iss of pkgIssues) {
      failed.push({ member: pkg, ...iss });
    }
  }
}

const elapsedMs = (performance.now() - t0).toFixed(2);
const report = {
  repoRoot,
  discoveredCount: discovered.length,
  discovered,
  passedCount: passed.length,
  passed,
  failedCount: failed.length,
  failed,
  unknownCount: unknown.length,
  unknown,
  elapsedMs: Number(elapsedMs),
};

console.log(JSON.stringify(report, null, 2));
if (failed.length > 0 || unknown.length > 0) {
  process.exit(1);
}
