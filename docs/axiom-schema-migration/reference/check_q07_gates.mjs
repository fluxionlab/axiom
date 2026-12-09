#!/usr/bin/env node
/**
 * Executable structural architecture, worktree write-boundary, runtime backward-compatibility,
 * and PostgreSQL isolation gate verifier for Q-07 (axiom-schema-migration).
 *
 * Population:
 *   1. All MoonBit packages structurally discovered via `moon.pkg` under `src/` plus required baseline packages.
 *      Any discovered package outside the authoritative 9-package DAG table is classified as UNKNOWN and FAILS.
 *   2. Worktree write-boundary & runtime backward-compatibility check: all changed/untracked files relative to
 *      merge-base with `--base-ref` (default: `origin/main` or `main`), verifying only `src/migration/**`,
 *      `src/runtime/**`, and `docs/axiom-schema-migration/**` are modified, and ZERO existing lines are removed
 *      from `src/runtime/pkg.generated.mbti`.
 *      Use `--skip-boundary` ONLY on post-merge `origin/main` clean-clone verification.
 *   3. PostgreSQL test isolation check against `axiom-pg-test` (127.0.0.1:55439): verifies reachability and
 *      zero leftover `axiom_test_<wt_hash>_*` databases for the target worktree.
 *
 * Usage:
 *   node docs/axiom-schema-migration/reference/check_q07_gates.mjs [repo_root]
 *     [--skip-pg] [--skip-boundary] [--base-ref <ref>] [--wt-hash <hex>]
 */
import fs from "node:fs";
import path from "node:path";
import { execFileSync, spawnSync } from "node:child_process";

const argv = process.argv.slice(2);
let repoRoot = process.cwd();
let skipPg = false;
let skipBoundary = false;
let baseRef = null;
let explicitWtHash = null;

for (let i = 0; i < argv.length; i++) {
  const a = argv[i];
  if (a === "--skip-pg") {
    skipPg = true;
  } else if (a === "--skip-boundary") {
    skipBoundary = true;
  } else if (a === "--base-ref" && i + 1 < argv.length) {
    baseRef = argv[++i];
  } else if (a === "--wt-hash" && i + 1 < argv.length) {
    explicitWtHash = argv[++i];
  } else if (!a.startsWith("--")) {
    repoRoot = a;
  }
}
repoRoot = fs.existsSync(repoRoot) ? fs.realpathSync(repoRoot) : path.resolve(repoRoot);
const srcRoot = path.join(repoRoot, "src");

function fnv1a32Hex(input) {
  let h = 0x811c9dc5;
  const buf = Buffer.from(input, "utf8");
  for (const b of buf) {
    h ^= b;
    h = Math.imul(h, 0x01000193) >>> 0;
  }
  return h.toString(16).padStart(8, "0");
}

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

const REQUIRED_PKGS = [
  "src",
  "src/core",
  "src/driver",
  "src/storage",
  "src/runtime",
  "src/computations",
  "src/activity",
  "src/async_computations",
];

const PRIMITIVE_TYPES = new Set([
  "Unit",
  "Bool",
  "Byte",
  "Char",
  "Int",
  "Int16",
  "Int32",
  "Int64",
  "UInt",
  "UInt16",
  "UInt32",
  "UInt64",
  "Float",
  "Double",
  "String",
  "Bytes",
  "Json",
]);

const OUT_OF_SCOPE_SIBLING_PKGS = new Map([
  [
    "src/activity",
    {
      owner: "Q-05 (src/activity)",
      nonBlockingBasis:
        "REQ-08 forbids Q-07 edits to src/activity/**; pre-existing container-only recursive tree on main without mut/Ref fields (concept 8)",
    },
  ],
  [
    "src/computations",
    {
      owner: "Q-04 (src/computations)",
      nonBlockingBasis:
        "REQ-08 forbids Q-07 edits to src/computations/**; pre-existing sibling package (concept 8)",
    },
  ],
  [
    "src/async_computations",
    {
      owner: "Q-06 (src/async_computations)",
      nonBlockingBasis:
        "REQ-08 forbids Q-07 edits to src/async_computations/**; pre-existing sibling package (concept 8)",
    },
  ],
]);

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

function stripCommentsAndStrings(src) {
  let out = "";
  let i = 0;
  while (i < src.length) {
    const c = src[i];
    const next = src[i + 1];
    if (c === "/" && next === "/") {
      while (i < src.length && src[i] !== "\n") i++;
      continue;
    }
    if (c === "/" && next === "*") {
      i += 2;
      while (i < src.length && !(src[i] === "*" && src[i + 1] === "/")) {
        if (src[i] === "\n") out += "\n";
        i++;
      }
      i += 2;
      continue;
    }
    if (c === "#" && next === "|") {
      while (i < src.length && src[i] !== "\n") i++;
      continue;
    }
    if (c === '"') {
      out += '""';
      i++;
      while (i < src.length) {
        if (src[i] === "\\") {
          i += 2;
          continue;
        }
        if (src[i] === '"') {
          i++;
          break;
        }
        if (src[i] === "\n") out += "\n";
        i++;
      }
      continue;
    }
    out += c;
    i++;
  }
  return out;
}

function stripCommentsKeepStrings(src) {
  let out = "";
  let i = 0;
  while (i < src.length) {
    const c = src[i];
    const next = src[i + 1];
    if (c === "/" && next === "/") {
      while (i < src.length && src[i] !== "\n") i++;
      continue;
    }
    if (c === "/" && next === "*") {
      i += 2;
      while (i < src.length && !(src[i] === "*" && src[i + 1] === "/")) {
        if (src[i] === "\n") out += "\n";
        i++;
      }
      i += 2;
      continue;
    }
    if (c === '"') {
      out += c;
      i++;
      while (i < src.length) {
        out += src[i];
        if (src[i] === "\\") {
          i++;
          if (i < src.length) out += src[i];
          i++;
          continue;
        }
        if (src[i] === '"') {
          i++;
          break;
        }
        i++;
      }
      continue;
    }
    out += c;
    i++;
  }
  return out;
}

function extractTopLevelLetBindings(cleanSrc) {
  const lines = cleanSrc.split("\n");
  const bindings = [];
  let depth = 0;
  let i = 0;
  while (i < lines.length) {
    const line = lines[i];
    const trimmed = line.trim();
    if (depth === 0 && /^(?:(?:pub(?:\([^)]*\))?|priv)\s+)?let\b/.test(trimmed)) {
      const startLine = i + 1;
      let text = trimmed;
      let localDepth = 0;
      const countDelta = (s) => {
        let d = 0;
        for (const ch of s) {
          if (ch === "{" || ch === "(" || ch === "[") d++;
          else if (ch === "}" || ch === ")" || ch === "]") d--;
        }
        return d;
      };
      localDepth += countDelta(trimmed);
      let j = i + 1;
      while (
        j < lines.length &&
        (localDepth > 0 ||
          /[=:,]$/.test(text.trim()) ||
          /->$/.test(text.trim()) ||
          (j === i + 1 && !text.includes("=") && /^\s*=/.test(lines[j])))
      ) {
        const nextTrim = lines[j].trim();
        if (nextTrim === "" && localDepth === 0 && !/[=:,]$/.test(text.trim())) break;
        text += " " + nextTrim;
        localDepth += countDelta(nextTrim);
        j++;
      }
      bindings.push({ line: startLine, text });
      depth += localDepth;
      if (depth < 0) depth = 0;
      i = j;
      continue;
    }
    for (const ch of line) {
      if (ch === "{" || ch === "(" || ch === "[") depth++;
      else if (ch === "}" || ch === ")" || ch === "]") depth = Math.max(0, depth - 1);
    }
    i++;
  }
  return bindings;
}

function extractTypeDecls(cleanSrc, fileName) {
  const decls = [];
  const lines = cleanSrc.split("\n");
  let depth = 0;
  for (let i = 0; i < lines.length; i++) {
    const line = lines[i];
    const trimmed = line.trim();
    const m =
      depth === 0 &&
      trimmed.match(
        /^(?:(?:pub(?:\([^)]*\))?|priv)\s+)?(struct|enum)\s+([A-Z][A-Za-z0-9_]*)(?:\[[^\]]*\])?\s*\{(.*)$/
      );
    if (m) {
      const kind = m[1];
      const name = m[2];
      const startLine = i + 1;
      let body = m[3];
      let braceDepth = 1;
      for (const ch of m[3]) {
        if (ch === "{") braceDepth++;
        else if (ch === "}") braceDepth--;
      }
      let j = i + 1;
      while (j < lines.length && braceDepth > 0) {
        const l = lines[j];
        body += "\n" + l;
        for (const ch of l) {
          if (ch === "{") braceDepth++;
          else if (ch === "}") braceDepth--;
        }
        j++;
      }
      const lastBrace = body.lastIndexOf("}");
      if (lastBrace >= 0) body = body.slice(0, lastBrace);
      const fields = [];
      if (kind === "struct") {
        for (const rawField of body.split(/\n|;/)) {
          const f = rawField.trim();
          if (!f) continue;
          const fm = f.match(/^(?:(?:pub|priv)\s+)?(mut\s+)?([a-zA-Z_][a-zA-Z0-9_]*)\s*:\s*(.+)$/);
          if (fm) {
            fields.push({
              isMut: Boolean(fm[1]),
              name: fm[2],
              typeExpr: fm[3].trim(),
            });
          }
        }
      } else {
        for (const rawLine of body.split("\n")) {
          const f = rawLine.trim();
          if (!f) continue;
          const em = f.match(/^([A-Z][A-Za-z0-9_]*)\s*\((.+)\)\s*$/);
          if (em) {
            fields.push({
              isMut: false,
              name: em[1],
              typeExpr: em[2].trim(),
            });
          }
        }
      }
      decls.push({ kind, name, fileName, line: startLine, fields });
      i = j - 1;
      continue;
    }
    for (const ch of line) {
      if (ch === "{") depth++;
      else if (ch === "}") depth = Math.max(0, depth - 1);
    }
  }
  return decls;
}

function findPerceusMutableCycles(decls) {
  const typeNames = new Set(decls.map((s) => s.name));
  const adj = new Map();
  for (const s of decls) {
    const edges = [];
    for (const f of s.fields) {
      const hasRef = /\bRef\s*\[/.test(f.typeExpr);
      const isDirectMutable = f.isMut || hasRef;
      const hasContainer = /\b(?:Array|FixedArray|Map|HashMap|HashSet|Set)\s*\[/.test(
        f.typeExpr
      );
      const typeTokens = f.typeExpr.match(/\b[A-Z][A-Za-z0-9_]*\b/g) || [];
      for (const tok of typeTokens) {
        if (typeNames.has(tok)) {
          edges.push({
            to: tok,
            directMutable: isDirectMutable,
            containerMutable: hasContainer,
            field: f.name,
          });
        }
      }
    }
    adj.set(s.name, edges);
  }

  const cycleByKey = new Map();

  for (const start of typeNames) {
    const stack = [
      { node: start, path: [start], hasDirectMut: false, hasContainerMut: false },
    ];
    while (stack.length > 0) {
      const cur = stack.pop();
      for (const edge of adj.get(cur.node) || []) {
        const nextDirectMut = cur.hasDirectMut || edge.directMutable;
        const nextContainerMut = cur.hasContainerMut || edge.containerMutable;
        if (edge.to === start) {
          if (nextDirectMut || nextContainerMut) {
            const kind = nextDirectMut ? "directMutable" : "containerOnly";
            const key = [...cur.path].sort().join(",");
            const existing = cycleByKey.get(key);
            if (!existing || (kind === "directMutable" && existing.kind !== "directMutable")) {
              cycleByKey.set(key, {
                kind,
                summary: `${cur.path.join(" -> ")} -> ${start} (via field '${edge.field}')`,
              });
            }
          }
          continue;
        }
        if (!cur.path.includes(edge.to) && cur.path.length < 12) {
          stack.push({
            node: edge.to,
            path: [...cur.path, edge.to],
            hasDirectMut: nextDirectMut,
            hasContainerMut: nextContainerMut,
          });
        }
      }
    }
  }
  return [...cycleByKey.values()];
}

function median(nums) {
  if (nums.length === 0) return 0;
  const sorted = [...nums].sort((a, b) => a - b);
  const mid = Math.floor(sorted.length / 2);
  return sorted.length % 2 === 0 ? (sorted[mid - 1] + sorted[mid]) / 2 : sorted[mid];
}

function isAllowedWritePath(relPath) {
  return (
    relPath.startsWith("src/migration/") ||
    relPath.startsWith("src/runtime/") ||
    relPath.startsWith("docs/axiom-schema-migration/")
  );
}

const t0 = performance.now();
const discovered = walkMoonPkgs(srcRoot);
const passed = [];
const failed = [];
const unknown = [];
const outOfScopeBaselineNotes = [];
const perMemberMs = {};

let writeBoundary = { checked: false };
let runtimeMbtiCompat = { checked: false };
const modifiedSiblingPkgs = new Set();

if (!skipBoundary) {
  const b0 = performance.now();
  try {
    let resolvedBase = baseRef;
    if (!resolvedBase) {
      for (const candidate of ["origin/main", "main"]) {
        const probe = spawnSync("git", ["rev-parse", "--verify", candidate], {
          cwd: repoRoot,
          encoding: "utf8",
        });
        if (probe.status === 0) {
          resolvedBase = candidate;
          break;
        }
      }
    }
    if (!resolvedBase) {
      failed.push({
        member: "boundary:write-scope",
        code: "BASE_REF_NOT_FOUND",
        detail: "Could not resolve base ref (origin/main or main) for write-boundary check",
      });
    } else {
      const mb = execFileSync("git", ["merge-base", resolvedBase, "HEAD"], {
        cwd: repoRoot,
        encoding: "utf8",
      }).trim();
      const committedOut = execFileSync("git", ["diff", "--name-only", `${mb}..HEAD`], {
        cwd: repoRoot,
        encoding: "utf8",
      });
      const workingOut = execFileSync("git", ["diff", "--name-only"], {
        cwd: repoRoot,
        encoding: "utf8",
      });
      const cachedOut = execFileSync("git", ["diff", "--cached", "--name-only"], {
        cwd: repoRoot,
        encoding: "utf8",
      });
      const untrackedOut = execFileSync(
        "git",
        ["ls-files", "--others", "--exclude-standard"],
        { cwd: repoRoot, encoding: "utf8" }
      );
      const changedSet = new Set(
        [committedOut, workingOut, cachedOut, untrackedOut]
          .join("\n")
          .split("\n")
          .map((s) => s.trim())
          .filter(Boolean)
      );
      const changedFiles = [...changedSet].sort();
      for (const f of changedFiles) {
        for (const sib of OUT_OF_SCOPE_SIBLING_PKGS.keys()) {
          if (f === sib || f.startsWith(`${sib}/`)) {
            modifiedSiblingPkgs.add(sib);
          }
        }
      }
      const violations = changedFiles.filter((f) => !isAllowedWritePath(f));
      writeBoundary = {
        checked: true,
        baseRef: resolvedBase,
        mergeBase: mb,
        changedCount: changedFiles.length,
        violations,
        elapsedMs: Number((performance.now() - b0).toFixed(2)),
      };
      if (violations.length > 0) {
        for (const v of violations) {
          failed.push({
            member: "boundary:write-scope",
            code: "WRITE_BOUNDARY_VIOLATION",
            detail: `File '${v}' is outside Q-07 allowed write paths (src/migration/**, src/runtime/**, docs/axiom-schema-migration/**)`,
          });
        }
      } else {
        passed.push("boundary:write-scope");
      }

      // Check src/runtime/pkg.generated.mbti strictly additive backward compatibility
      const mbtiDiff = execFileSync(
        "git",
        ["diff", mb, "--", "src/runtime/pkg.generated.mbti"],
        { cwd: repoRoot, encoding: "utf8" }
      );
      const removedLines = mbtiDiff
        .split("\n")
        .filter((l) => l.startsWith("-") && !l.startsWith("---"));
      const addedLines = mbtiDiff
        .split("\n")
        .filter((l) => l.startsWith("+") && !l.startsWith("+++"));
      runtimeMbtiCompat = {
        checked: true,
        mergeBase: mb,
        removedCount: removedLines.length,
        addedCount: addedLines.length,
        removedSample: removedLines.slice(0, 5),
      };
      if (removedLines.length > 0) {
        failed.push({
          member: "compat:runtime-mbti",
          code: "RUNTIME_MBTI_BREAKING_CHANGE",
          detail: `src/runtime/pkg.generated.mbti removed/modified ${removedLines.length} existing line(s): ${removedLines.slice(0, 3).join(" | ")}`,
        });
      } else {
        passed.push("compat:runtime-mbti");
      }
    }
  } catch (err) {
    writeBoundary = {
      checked: true,
      error: String(err.message || err),
      elapsedMs: Number((performance.now() - b0).toFixed(2)),
    };
    failed.push({
      member: "boundary:write-scope",
      code: "WRITE_BOUNDARY_CHECK_ERROR",
      detail: `Failed to evaluate write boundary: ${err.message}`,
    });
  }
}

for (const req of REQUIRED_PKGS) {
  if (!discovered.includes(req)) {
    failed.push({
      member: req,
      code: "MISSING_REQUIRED_PKG",
      detail: "Required package moon.pkg not found",
    });
  }
}

for (const pkg of discovered) {
  const m0 = performance.now();
  if (!ALLOWED_DAG.has(pkg)) {
    unknown.push({
      member: pkg,
      code: "UNKNOWN_PKG",
      detail: "Package not in authoritative DAG table (docs/agent-project-profile.md §4)",
    });
    perMemberMs[pkg] = Number((performance.now() - m0).toFixed(2));
    continue;
  }
  const pkgIssues = [];
  const pkgFile = path.join(repoRoot, pkg, "moon.pkg");
  const pkgText = stripCommentsKeepStrings(fs.readFileSync(pkgFile, "utf8"));
  const allowed = ALLOWED_DAG.get(pkg);

  // 1. Strict DAG check
  const importRegex = /"(fluxionlab\/axiom(?:\/[a-z0-9_]+)?)"/g;
  for (const m of pkgText.matchAll(importRegex)) {
    const dep = m[1];
    if (!allowed.has(dep)) {
      pkgIssues.push({
        code: "DAG_VIOLATION",
        detail: `${pkg} imports disallowed ${dep}`,
      });
    }
  }

  // 2. FFI / C-link config outside src/driver
  if (
    pkg !== "src/driver" &&
    (pkgText.includes("native-stub") ||
      pkgText.includes("cc-link-flags") ||
      pkgText.includes("stub-cc-flags"))
  ) {
    pkgIssues.push({
      code: "FFI_CONFIG_OUTSIDE_DRIVER",
      detail: `${pkg}/moon.pkg declares native-stub, stub-cc-flags, or cc-link-flags outside src/driver`,
    });
  }

  // 3. src/core target purity
  if (
    pkg === "src/core" &&
    /(?:\bsupported_targets\s*[:=]|"supported[-_]targets"\s*[:=])/.test(pkgText)
  ) {
    pkgIssues.push({
      code: "CORE_TARGET_RESTRICTION",
      detail: "src/core/moon.pkg must not restrict supported_targets",
    });
  }

  const dirFull = path.join(repoRoot, pkg);
  const mbtFiles = fs
    .readdirSync(dirFull)
    .filter((f) => f.endsWith(".mbt"))
    .sort();
  let prodFileCount = 0;
  const pkgDecls = [];

  for (const f of mbtFiles) {
    const rawContent = fs.readFileSync(path.join(dirFull, f), "utf8");
    const keepStrings = stripCommentsKeepStrings(rawContent);
    const noStrings = stripCommentsAndStrings(rawContent);

    // Safety guard on ALL .mbt files (prod + test): never target host PG 5432 or iris-wt-*
    if (/(?:127\.0\.0\.1|localhost):5432\b/.test(keepStrings) || /\biris-wt-/.test(keepStrings)) {
      pkgIssues.push({
        code: "FORBIDDEN_HOST_PG_TARGET",
        detail: `${pkg}/${f} references forbidden host PostgreSQL 5432 or iris-wt-* container`,
      });
    }

    if (f.endsWith("_test.mbt") || f.endsWith("_wbtest.mbt")) continue;
    prodFileCount += 1;

    // 4a. No extern FFI or #external outside src/driver
    if (pkg !== "src/driver") {
      if (/\bextern\s+"[^"]+"/i.test(keepStrings)) {
        pkgIssues.push({
          code: "EXTERN_OUTSIDE_DRIVER",
          detail: `${pkg}/${f} contains extern FFI outside src/driver`,
        });
      }
      if (/^\s*#external\b/m.test(noStrings)) {
        pkgIssues.push({
          code: "EXTERNAL_TYPE_OUTSIDE_DRIVER",
          detail: `${pkg}/${f} declares #external FFI type outside src/driver`,
        });
      }
    }

    // 4b. No top-level mutable state or mutable registries
    const topLets = extractTopLevelLetBindings(noStrings);
    for (const b of topLets) {
      if (/\blet\s+mut\b/.test(b.text)) {
        pkgIssues.push({
          code: "GLOBAL_MUTABLE_STATE",
          detail: `${pkg}/${f}:${b.line} declares top-level 'let mut'`,
        });
      } else if (
        /(?:\bRef::new\b|\bRef\s*\(|@ref\.new\b|\bRef\s*\[|\bMap::new\b|\bMap::from_array\b|\bMap\s*\[|\bArray::new\b|\bArray::make\b|\bArray\s*\[|\bFixedArray\b|\bHashMap\b|\bHashSet\b|\bSet::new\b|=\s*\{\s*\}|=\s*\[\s*\])/.test(
          b.text
        )
      ) {
        pkgIssues.push({
          code: "GLOBAL_MUTABLE_REGISTRY",
          detail: `${pkg}/${f}:${b.line} declares top-level mutable container/Ref binding`,
        });
      }
    }

    // 4c. No deprecated suffix derive(...)
    if (/\}\s*derive\s*\(/.test(noStrings)) {
      pkgIssues.push({
        code: "DEPRECATED_DERIVE_SYNTAX",
        detail: `${pkg}/${f} uses deprecated suffix derive(...)`,
      });
    }

    // 4d. src/core immutability
    if (pkg === "src/core" && /\bRef\s*\[/.test(noStrings)) {
      pkgIssues.push({
        code: "CORE_MUTABLE_REF",
        detail: `${pkg}/${f} uses mutable Ref[...] in immutable core layer`,
      });
    }

    // 4e. Struct/enum immutability & Perceus ref check
    const fileDecls = extractTypeDecls(noStrings, f);
    for (const s of fileDecls) {
      if (pkg === "src/core" && s.kind === "struct") {
        for (const field of s.fields) {
          if (field.isMut) {
            pkgIssues.push({
              code: "CORE_MUTABLE_FIELD",
              detail: `${pkg}/${f}:${s.line} struct ${s.name} declares mutable field '${field.name}'`,
            });
          }
        }
      }
      if (
        (pkg === "src/storage" ||
          pkg === "src/runtime" ||
          pkg === "src/async_computations" ||
          pkg === "src/migration") &&
        s.kind === "struct"
      ) {
        for (const field of s.fields) {
          const refMatch = field.typeExpr.match(/\bRef\s*\[([^\]]+)\]/);
          if (refMatch) {
            const innerTokens = refMatch[1].match(/\b[A-Z][A-Za-z0-9_]*\b/g) || [];
            const nonPrimitive = innerTokens.filter((t) => !PRIMITIVE_TYPES.has(t));
            if (nonPrimitive.length > 0) {
              pkgIssues.push({
                code: "PERCEUS_REF_STRUCT_FIELD",
                detail: `${pkg}/${f}:${s.line} struct ${s.name}.${field.name} wraps non-primitive type(s) [${nonPrimitive.join(", ")}] in Ref[...]`,
              });
            }
          }
        }
      }
      pkgDecls.push(s);
    }
  }

  // 4f. Perceus mutable struct/enum reference cycles
  const mutableCycles = findPerceusMutableCycles(pkgDecls);
  for (const cyc of mutableCycles) {
    if (cyc.kind === "directMutable") {
      pkgIssues.push({
        code: "PERCEUS_MUTABLE_CYCLE",
        detail: `${pkg} contains direct mutable (mut/Ref) type reference cycle: ${cyc.summary}`,
      });
    } else if (OUT_OF_SCOPE_SIBLING_PKGS.has(pkg) && !modifiedSiblingPkgs.has(pkg)) {
      const meta = OUT_OF_SCOPE_SIBLING_PKGS.get(pkg);
      outOfScopeBaselineNotes.push({
        member: pkg,
        code: "OUT_OF_SCOPE_CONTAINER_TREE_CYCLE",
        detail: `${pkg} contains container-only recursive tree cycle (no mut/Ref): ${cyc.summary}`,
        owner: meta.owner,
        nonBlockingBasis: meta.nonBlockingBasis,
      });
    } else {
      pkgIssues.push({
        code: "PERCEUS_MUTABLE_CYCLE",
        detail: `${pkg} contains mutable type reference cycle: ${cyc.summary}`,
      });
    }
  }

  if (prodFileCount === 0) {
    pkgIssues.push({
      code: "EMPTY_PACKAGE",
      detail: `${pkg} has no production .mbt files`,
    });
  }

  if (!fs.existsSync(path.join(dirFull, "pkg.generated.mbti"))) {
    pkgIssues.push({
      code: "MISSING_MBTI",
      detail: `${pkg}/pkg.generated.mbti missing`,
    });
  }

  perMemberMs[pkg] = Number((performance.now() - m0).toFixed(2));
  if (pkgIssues.length === 0) {
    passed.push(pkg);
  } else {
    for (const iss of pkgIssues) {
      failed.push({ member: pkg, ...iss });
    }
  }
}

// PostgreSQL isolated container cleanliness check
let pgIsolation = { checked: false };
if (!skipPg) {
  const pgT0 = performance.now();
  const wtHash = explicitWtHash || fnv1a32Hex(repoRoot);
  const pgHost = process.env.AXIOM_PG_HOST || "127.0.0.1";
  const pgPort = process.env.AXIOM_PG_PORT || "55439";
  const pgUser = process.env.AXIOM_PG_USER || "axiom";
  const pgPassword = process.env.AXIOM_PG_PASSWORD || "axiom";
  const pgDb = process.env.AXIOM_PG_DB || "axiom_default";

  if (pgPort === "5432") {
    failed.push({
      member: "pg:isolation",
      code: "FORBIDDEN_HOST_PG_PORT",
      detail: "AXIOM_PG_PORT must never be 5432",
    });
  } else {
    try {
      const env = {
        ...process.env,
        PGPASSWORD: pgPassword,
        PATH: `/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:${process.env.PATH || ""}`,
      };
      const out = execFileSync(
        "psql",
        [
          "-h",
          pgHost,
          "-p",
          pgPort,
          "-U",
          pgUser,
          "-d",
          pgDb,
          "-tAc",
          `SELECT datname FROM pg_database WHERE datname LIKE 'axiom_test_${wtHash}_%' ORDER BY datname;`,
        ],
        { env, encoding: "utf8" }
      );
      const orphans = out
        .split("\n")
        .map((s) => s.trim())
        .filter(Boolean);
      const allTestDbsOut = execFileSync(
        "psql",
        [
          "-h",
          pgHost,
          "-p",
          pgPort,
          "-U",
          pgUser,
          "-d",
          pgDb,
          "-tAc",
          "SELECT count(*) FROM pg_database WHERE datname LIKE 'axiom_test_%';",
        ],
        { env, encoding: "utf8" }
      ).trim();
      pgIsolation = {
        checked: true,
        endpoint: `${pgHost}:${pgPort}/${pgDb}`,
        wtHash,
        orphanDbsForWorktree: orphans,
        totalAxiomTestDbs: Number(allTestDbsOut || 0),
        elapsedMs: Number((performance.now() - pgT0).toFixed(2)),
      };
      if (orphans.length > 0) {
        failed.push({
          member: "pg:isolation",
          code: "ORPHAN_PG_TEST_DB",
          detail: `Found ${orphans.length} leftover test database(s) for worktree ${wtHash}: ${orphans.join(", ")}`,
        });
      } else {
        passed.push("pg:isolation");
      }
    } catch (err) {
      pgIsolation = {
        checked: true,
        endpoint: `${pgHost}:${pgPort}/${pgDb}`,
        error: String(err.message || err),
        elapsedMs: Number((performance.now() - pgT0).toFixed(2)),
      };
      failed.push({
        member: "pg:isolation",
        code: "PG_UNREACHABLE",
        detail: `Failed to reach isolated PostgreSQL at ${pgHost}:${pgPort}: ${err.message}`,
      });
    }
  }
}

const pkgLatencies = Object.values(perMemberMs);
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
  outOfScopeBaselineNotesCount: outOfScopeBaselineNotes.length,
  outOfScopeBaselineNotes,
  perMemberMs,
  medianPkgMs: Number(median(pkgLatencies).toFixed(2)),
  writeBoundary,
  runtimeMbtiCompat,
  pgIsolation,
  elapsedMs: Number((performance.now() - t0).toFixed(2)),
};

console.log(JSON.stringify(report, null, 2));
if (failed.length > 0 || unknown.length > 0) {
  process.exit(1);
}
