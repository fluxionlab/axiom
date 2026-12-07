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

const PRIMITIVE_TYPES = new Set([
  "Unit",
  "Bool",
  "Byte",
  "Char",
  "Int",
  "Int16",
  "Int64",
  "UInt",
  "UInt16",
  "UInt64",
  "Float",
  "Double",
  "String",
  "Bytes",
  "Json",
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
  // Replace comments and string literals (preserving newlines for line numbers)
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
    if (c === "#") {
      // Handle MoonBit raw multiline strings #| ...
      if (next === "|") {
        while (i < src.length && src[i] !== "\n") i++;
        continue;
      }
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

/**
 * Extract top-level `let` statements (including multi-line definitions) by tracking brace/paren/bracket depth.
 */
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
      // Continue collecting while delimiters are open, or if current text ends with '=' or ':' or '->' or ','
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

/**
 * Extract struct declarations and their fields for Perceus mutability & cycle analysis.
 */
function extractStructDecls(cleanSrc, fileName) {
  const structs = [];
  const lines = cleanSrc.split("\n");
  let depth = 0;
  for (let i = 0; i < lines.length; i++) {
    const line = lines[i];
    const trimmed = line.trim();
    const m =
      depth === 0 &&
      trimmed.match(
        /^(?:(?:pub(?:\([^)]*\))?|priv)\s+)?struct\s+([A-Z][A-Za-z0-9_]*)(?:\[[^\]]*\])?\s*\{(.*)$/
      );
    if (m) {
      const name = m[1];
      const startLine = i + 1;
      let body = m[2];
      let braceDepth = 1;
      for (const ch of m[2]) {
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
      // Trim trailing closing brace
      const lastBrace = body.lastIndexOf("}");
      if (lastBrace >= 0) body = body.slice(0, lastBrace);
      const fields = [];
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
      structs.push({ name, fileName, line: startLine, fields });
      i = j - 1;
      continue;
    }
    for (const ch of line) {
      if (ch === "{") depth++;
      else if (ch === "}") depth = Math.max(0, depth - 1);
    }
  }
  return structs;
}

/**
 * Find any directed cycle among structs in a package where at least one edge is mutable
 * (via `mut` field, `Ref[...]`, or mutable container `Array`/`Map`/`FixedArray`/`HashMap`/`HashSet`/`Set`).
 */
function findPerceusMutableCycles(structs) {
  const structNames = new Set(structs.map((s) => s.name));
  // adj: structName -> Array<{ to: string, mutable: boolean, field: string }>
  const adj = new Map();
  for (const s of structs) {
    const edges = [];
    for (const f of s.fields) {
      const hasMutableContainer = /\b(?:Ref|Array|FixedArray|Map|HashMap|HashSet|Set)\s*\[/.test(
        f.typeExpr
      );
      const isMutableEdge = f.isMut || hasMutableContainer;
      const typeTokens = f.typeExpr.match(/\b[A-Z][A-Za-z0-9_]*\b/g) || [];
      for (const tok of typeTokens) {
        if (structNames.has(tok)) {
          edges.push({ to: tok, mutable: isMutableEdge, field: f.name });
        }
      }
    }
    adj.set(s.name, edges);
  }

  const cycles = [];
  const reported = new Set();

  for (const start of structNames) {
    // DFS finding simple cycles returning to `start` that include at least one mutable edge
    const stack = [{ node: start, path: [start], hasMut: false }];
    while (stack.length > 0) {
      const cur = stack.pop();
      for (const edge of adj.get(cur.node) || []) {
        const nextMut = cur.hasMut || edge.mutable;
        if (edge.to === start) {
          if (nextMut) {
            const key = [...cur.path].sort().join(",");
            if (!reported.has(key)) {
              reported.add(key);
              cycles.push(`${cur.path.join(" -> ")} -> ${start} (via field '${edge.field}')`);
            }
          }
          continue;
        }
        if (!cur.path.includes(edge.to) && cur.path.length < 12) {
          stack.push({
            node: edge.to,
            path: [...cur.path, edge.to],
            hasMut: nextMut,
          });
        }
      }
    }
  }
  return cycles;
}

const t0 = performance.now();
const discovered = walkMoonPkgs(srcRoot);
const passed = [];
const failed = [];
const unknown = [];

for (const req of REQUIRED_Q01_PKGS) {
  if (!discovered.includes(req)) {
    failed.push({
      member: req,
      code: "MISSING_REQUIRED_PKG",
      detail: "Required Q-01 package moon.pkg not found",
    });
  }
}

for (const pkg of discovered) {
  if (!ALLOWED_DAG.has(pkg)) {
    unknown.push({
      member: pkg,
      code: "UNKNOWN_PKG",
      detail: "Package not in authoritative DAG table (docs/agent-project-profile.md §4)",
    });
    continue;
  }
  const pkgIssues = [];
  const pkgFile = path.join(repoRoot, pkg, "moon.pkg");
  const pkgText = stripCommentsKeepStrings(fs.readFileSync(pkgFile, "utf8"));
  const allowed = ALLOWED_DAG.get(pkg);

  // 1. Strict DAG check on local fluxionlab/axiom imports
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

  // 2. Check native-stub / C-link outside src/driver
  if (
    pkg !== "src/driver" &&
    (pkgText.includes("native-stub") || pkgText.includes("cc-link-flags"))
  ) {
    pkgIssues.push({
      code: "FFI_CONFIG_OUTSIDE_DRIVER",
      detail: `${pkg}/moon.pkg declares native-stub or cc-link-flags outside src/driver`,
    });
  }

  // 3. Check src/core has no supported_targets restriction (both `=` and `:` options syntax)
  if (
    pkg === "src/core" &&
    /(?:\bsupported_targets\s*[:=]|"supported[-_]targets"\s*[:=])/.test(pkgText)
  ) {
    pkgIssues.push({
      code: "CORE_TARGET_RESTRICTION",
      detail:
        "src/core/moon.pkg must support native, js, and wasm-gc without restricting supported_targets",
    });
  }

  // 4. Inspect all non-test .mbt files in package
  const dirFull = path.join(repoRoot, pkg);
  const mbtFiles = fs
    .readdirSync(dirFull)
    .filter((f) => f.endsWith(".mbt"))
    .sort();
  let prodFileCount = 0;
  const pkgStructs = [];

  for (const f of mbtFiles) {
    if (f.endsWith("_test.mbt") || f.endsWith("_wbtest.mbt")) continue;
    prodFileCount += 1;
    const rawContent = fs.readFileSync(path.join(dirFull, f), "utf8");
    const keepStrings = stripCommentsKeepStrings(rawContent);
    const noStrings = stripCommentsAndStrings(rawContent);

    // 4a. No extern FFI (any language/case) or #external opaque FFI outside src/driver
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

    // 4b. No global mutable state or mutable global registries (single-line or multi-line, pub/priv/bare let)
    const topLets = extractTopLevelLetBindings(noStrings);
    for (const b of topLets) {
      if (/\blet\s+mut\b/.test(b.text)) {
        pkgIssues.push({
          code: "GLOBAL_MUTABLE_STATE",
          detail: `${pkg}/${f}:${b.line} declares top-level 'let mut'`,
        });
      } else if (
        /(?:\bRef::new\b|@ref\.new\b|\bRef\s*\[|\bMap::new\b|\bMap::from_array\b|\bMap\s*\[|\bArray::new\b|\bArray::make\b|\bArray\s*\[|\bFixedArray\b|\bHashMap\b|\bHashSet\b|\bSet::new\b|=\s*\{\s*\}|=\s*\[\s*\])/.test(
          b.text
        )
      ) {
        pkgIssues.push({
          code: "GLOBAL_MUTABLE_REGISTRY",
          detail: `${pkg}/${f}:${b.line} declares top-level mutable container/Ref binding`,
        });
      }
    }

    // 4c. No deprecated suffix derive(...) syntax
    if (/\}\s*derive\s*\(/.test(noStrings)) {
      pkgIssues.push({
        code: "DEPRECATED_DERIVE_SYNTAX",
        detail: `${pkg}/${f} uses deprecated suffix derive(...)`,
      });
    }

    // 4d. src/core immutability: no Ref[...] anywhere in production code
    if (pkg === "src/core" && /\bRef\s*\[/.test(noStrings)) {
      pkgIssues.push({
        code: "CORE_MUTABLE_REF",
        detail: `${pkg}/${f} uses mutable Ref[...] in immutable core declaration layer`,
      });
    }

    // 4e. Collect structs for immutability & Perceus cycle checking
    const fileStructs = extractStructDecls(noStrings, f);
    for (const s of fileStructs) {
      if (pkg === "src/core") {
        for (const field of s.fields) {
          if (field.isMut) {
            pkgIssues.push({
              code: "CORE_MUTABLE_FIELD",
              detail: `${pkg}/${f}:${s.line} struct ${s.name} declares mutable field '${field.name}' in immutable core layer`,
            });
          }
        }
      }
      if (pkg === "src/storage" || pkg === "src/runtime") {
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
      pkgStructs.push(s);
    }
  }

  // 4f. Package-wide Perceus mutable reference-cycle detection across structs
  const mutableCycles = findPerceusMutableCycles(pkgStructs);
  for (const cyc of mutableCycles) {
    pkgIssues.push({
      code: "PERCEUS_MUTABLE_CYCLE",
      detail: `${pkg} contains mutable struct reference cycle: ${cyc}`,
    });
  }

  if (prodFileCount === 0) {
    pkgIssues.push({
      code: "EMPTY_PACKAGE",
      detail: `${pkg} has no production .mbt files`,
    });
  }

  // 5. Check pkg.generated.mbti exists for discovered package
  if (!fs.existsSync(path.join(dirFull, "pkg.generated.mbti"))) {
    pkgIssues.push({
      code: "MISSING_MBTI",
      detail: `${pkg}/pkg.generated.mbti missing`,
    });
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
