#!/usr/bin/env node
/**
 * Executable structural architecture, parallel write-boundary & PostgreSQL isolation gate verifier
 * for Q-04 (axiom-computations-full).
 *
 * Population:
 *   1. All MoonBit packages structurally discovered via `moon.pkg` under `src/` plus required packages.
 *      Any discovered package outside the authoritative DAG table is classified as UNKNOWN and FAILS.
 *   2. Parallel worktree exclusive write boundary (`git:write-boundary`): all modified/untracked files
 *      relative to `git merge-base <base> HEAD` (default base: `origin/main`) must fall strictly inside
 *      `src/computations/**` or `docs/axiom-computations-full/**`.
 *   3. PostgreSQL test isolation check (`pg:isolation`) against `axiom-pg-test` (127.0.0.1:55439):
 *      verifies reachability and zero leftover `axiom_test_<wt_hash>_*` databases for this worktree.
 *
 * Usage:
 *   node docs/axiom-computations-full/reference/check_q04_gates.mjs [repo_root]
 *     [--skip-pg] [--skip-write-boundary] [--base <git_ref>] [--wt-hash <hex>]
 */
import fs from "node:fs";
import path from "node:path";
import { execFileSync } from "node:child_process";

const argv = process.argv.slice(2);
let repoRoot = process.cwd();
let skipPg = false;
let skipWriteBoundary = false;
let baseRef = "origin/main";
let explicitWtHash = null;

for (let i = 0; i < argv.length; i++) {
  const a = argv[i];
  if (a === "--skip-pg") {
    skipPg = true;
  } else if (a === "--skip-write-boundary") {
    skipWriteBoundary = true;
  } else if (a === "--base" && i + 1 < argv.length) {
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

function findPerceusMutableCycles(decls, strictContainers = true) {
  const typeNames = new Set(decls.map((s) => s.name));
  const adj = new Map();
  for (const s of decls) {
    const edges = [];
    for (const f of s.fields) {
      const hasMutableContainer = strictContainers
        ? /\b(?:Ref|Array|FixedArray|Map|HashMap|HashSet|Set)\s*\[/.test(f.typeExpr)
        : /\bRef\s*\[/.test(f.typeExpr);
      const isMutableEdge = f.isMut || hasMutableContainer;
      const typeTokens = f.typeExpr.match(/\b[A-Z][A-Za-z0-9_]*\b/g) || [];
      for (const tok of typeTokens) {
        if (typeNames.has(tok)) {
          edges.push({ to: tok, mutable: isMutableEdge, field: f.name });
        }
      }
    }
    adj.set(s.name, edges);
  }

  const cycles = [];
  const reported = new Set();

  for (const start of typeNames) {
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

function median(nums) {
  if (nums.length === 0) return 0;
  const sorted = [...nums].sort((a, b) => a - b);
  const mid = Math.floor(sorted.length / 2);
  return sorted.length % 2 === 0 ? (sorted[mid - 1] + sorted[mid]) / 2 : sorted[mid];
}

const t0 = performance.now();
const discovered = walkMoonPkgs(srcRoot);
const passed = [];
const failed = [];
const unknown = [];
const perMemberMs = {};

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

    if (/(?:127\.0\.0\.1|localhost):5432\b/.test(keepStrings) || /\biris-wt-/.test(keepStrings)) {
      pkgIssues.push({
        code: "FORBIDDEN_HOST_PG_TARGET",
        detail: `${pkg}/${f} references forbidden host PostgreSQL 5432 or iris-wt-* container`,
      });
    }

    if (f.endsWith("_test.mbt") || f.endsWith("_wbtest.mbt")) continue;
    prodFileCount += 1;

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

    if (/\}\s*derive\s*\(/.test(noStrings)) {
      pkgIssues.push({
        code: "DEPRECATED_DERIVE_SYNTAX",
        detail: `${pkg}/${f} uses deprecated suffix derive(...)`,
      });
    }

    if (pkg === "src/core" && /\bRef\s*\[/.test(noStrings)) {
      pkgIssues.push({
        code: "CORE_MUTABLE_REF",
        detail: `${pkg}/${f} uses mutable Ref[...] in immutable core layer`,
      });
    }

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
        (pkg === "src/storage" || pkg === "src/runtime" || pkg === "src/computations") &&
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

  const strictContainers =
    pkg !== "src/activity" &&
    pkg !== "src/async_computations" &&
    pkg !== "src/migration";
  const mutableCycles = findPerceusMutableCycles(pkgDecls, strictContainers);
  for (const cyc of mutableCycles) {
    pkgIssues.push({
      code: "PERCEUS_MUTABLE_CYCLE",
      detail: `${pkg} contains mutable type reference cycle: ${cyc}`,
    });
  }

  // Structural single-authority invariant for src/computations (closes D-C1-01 / D-C4-01 multi-copy drift):
  // All 6 aggregation operators (Count, Summation, WeightedSummation, Average, Every, Any) must
  // route relation-binding dispatch, cross-entity JoinTableLink per-edge state (`__axiom_agg_item__`),
  // and full/incremental storage queries through a SINGLE authoritative owner file.
  if (pkg === "src/computations") {
    const bindingOwners = [];
    const joinStateOwners = [];
    const aggOperatorFiles = [];
    const extractTopLevelFns = (cleanSrc) => {
      const lines = cleanSrc.split("\n");
      const fns = [];
      let depth = 0;
      for (let i = 0; i < lines.length; i++) {
        const trimmed = lines[i].trim();
        const m =
          depth === 0 &&
          trimmed.match(
            /^(?:(?:pub(?:\([^)]*\))?|priv)\s+)?(?:async\s+)?fn\s+([A-Za-z0-9_:]+)\s*\(/
          );
        if (m) {
          const name = m[1];
          let sig = "";
          let body = "";
          let braceDepth = 0;
          let sawBrace = false;
          let j = i;
          while (j < lines.length) {
            const l = lines[j];
            if (!sawBrace) {
              const idx = l.indexOf("{");
              if (idx >= 0) {
                sig += l.slice(0, idx);
                const rest = l.slice(idx);
                body += rest + "\n";
                for (const ch of rest) {
                  if (ch === "{") braceDepth++;
                  else if (ch === "}") braceDepth--;
                }
                sawBrace = true;
              } else {
                sig += l + "\n";
              }
            } else {
              body += l + "\n";
              for (const ch of l) {
                if (ch === "{") braceDepth++;
                else if (ch === "}") braceDepth--;
              }
            }
            j++;
            if (sawBrace && braceDepth <= 0) break;
          }
          fns.push({ name, sig, body });
          i = j - 1;
          continue;
        }
        for (const ch of lines[i]) {
          if (ch === "{") depth++;
          else if (ch === "}") depth = Math.max(0, depth - 1);
        }
      }
      return fns;
    };

    const prodFiles = [];
    for (const f of mbtFiles) {
      if (f.endsWith("_test.mbt") || f.endsWith("_wbtest.mbt")) continue;
      const rawContent = fs.readFileSync(path.join(dirFull, f), "utf8");
      const keepStrings = stripCommentsKeepStrings(rawContent);
      const noStrings = stripCommentsAndStrings(rawContent);
      prodFiles.push({ f, keepStrings, noStrings, fns: extractTopLevelFns(noStrings) });

      const hasBindingDispatch =
        /\bAggRelationBinding::[A-Z]/.test(noStrings) ||
        /\bRelationLayout::JoinTable\b/.test(noStrings);
      if (hasBindingDispatch) bindingOwners.push(f);

      const hasJoinItemState =
        /"__axiom_agg_item__/.test(keepStrings) ||
        /\b(?:agg_item_state_key|read_agg_join_item_state|write_agg_join_item_state|merge_link_and_target_record|fetch_join_links_for_host|fetch_join_links_between|link_belongs_to_host|link_other_endpoint_id|precompute_join_nested_atoms)\b/.test(
          noStrings
        );
      if (hasJoinItemState) joinStateOwners.push(f);

      const isAggOperatorFile =
        /\bimpl\s+@runtime\.ComputationHandle\b/.test(noStrings) &&
        /\b(?:AggRelationBinding|resolve_agg_binding|CountSpec|SummationSpec|WeightedSummationSpec|AverageSpec|EverySpec|AnySpec)\b/.test(
          noStrings
        );
      if (isAggOperatorFile) {
        aggOperatorFiles.push({ f, noStrings });
      }
    }

    // Structural single-authority invariant for BoolExp -> @storage.MatchExp compilation
    // (closes D-C7-01 hand-rolled MatchOp -> MatchExp translation drift):
    // 1. `src/computations` MUST delegate BoolExp -> MatchExp compilation to the single
    //    upstream authoritative compiler `@storage.bool_exp_to_match_exp`.
    // 2. NO production file in `src/computations` may hand-construct predicate-operator
    //    `MatchExp::` variants (Ne/Gt/Gte/Lt/Lte/IsNull/IsNotNull/NotIn/Like/NotLike/
    //    Contains/StartsWith/EndsWith/Between/FieldRef/RelationMatch/RelationLinkMatch/CustomOp).
    // 3. NO top-level function in `src/computations` (regardless of name/file) may return
    //    `@storage.MatchExp`/`MatchExp?` while constructing `MatchExp::` directly, nor both
    //    match `@core.MatchOp::` and construct any `MatchExp::` variant.
    let authoritativeMatchCompilerCalls = 0;
    const forbiddenMatchExpOpRe =
      /(?:@storage\.)?MatchExp::(?:Ne|Gt|Gte|Lt|Lte|IsNull|IsNotNull|NotIn|Like|NotLike|Contains|StartsWith|EndsWith|Between|FieldRef|RelationMatch|RelationLinkMatch|CustomOp)\b/;
    for (const pf of prodFiles) {
      if (/@storage\.bool_exp_to_match_exp\s*\(/.test(pf.noStrings)) {
        authoritativeMatchCompilerCalls++;
      }
      const opMatch = pf.noStrings.match(forbiddenMatchExpOpRe);
      if (opMatch) {
        pkgIssues.push({
          code: "SINGLE_BOOL_EXP_MATCH_COMPILER",
          detail: `${pkg}/${pf.f} hand-constructs ${opMatch[0]} instead of delegating to @storage.bool_exp_to_match_exp`,
        });
      }
      for (const fn of pf.fns) {
        const returnsMatchExp = /->\s*(?:@storage\.)?MatchExp\b/.test(fn.sig);
        const constructsMatchExp = /(?:@storage\.)?MatchExp::[A-Z]/.test(
          fn.body
        );
        const matchesMatchOp = /(?:@core\.)?MatchOp::[A-Z]/.test(fn.body);
        if (returnsMatchExp && constructsMatchExp) {
          pkgIssues.push({
            code: "SINGLE_BOOL_EXP_MATCH_COMPILER",
            detail: `${pkg}/${pf.f} function ${fn.name} constructs MatchExp directly instead of delegating to @storage.bool_exp_to_match_exp`,
          });
        } else if (matchesMatchOp && constructsMatchExp) {
          pkgIssues.push({
            code: "SINGLE_BOOL_EXP_MATCH_COMPILER",
            detail: `${pkg}/${pf.f} function ${fn.name} hand-translates @core.MatchOp into @storage.MatchExp instead of delegating to @storage.bool_exp_to_match_exp`,
          });
        }
      }
    }
    if (authoritativeMatchCompilerCalls < 1) {
      pkgIssues.push({
        code: "SINGLE_BOOL_EXP_MATCH_COMPILER",
        detail: `${pkg} must delegate BoolExp -> @storage.MatchExp compilation to @storage.bool_exp_to_match_exp (found 0 calls)`,
      });
    }

    if (bindingOwners.length !== 1) {
      pkgIssues.push({
        code: "SINGLE_AGG_BINDING_OWNER",
        detail: `${pkg} must have exactly 1 authoritative AggRelationBinding / JoinTable execution owner, found ${bindingOwners.length}: [${bindingOwners.join(", ")}]`,
      });
    }
    if (
      joinStateOwners.length !== 1 ||
      (bindingOwners.length === 1 && joinStateOwners[0] !== bindingOwners[0])
    ) {
      pkgIssues.push({
        code: "SINGLE_JOIN_ITEM_STATE_OWNER",
        detail: `${pkg} must have exactly 1 authoritative cross-entity JoinTableLink per-edge state owner matching the binding owner [${bindingOwners.join(", ")}], found [${joinStateOwners.join(", ")}]`,
      });
    }

    const ownerFile = bindingOwners.length === 1 ? bindingOwners[0] : null;
    for (const op of aggOperatorFiles) {
      if (op.f === ownerFile) continue;
      if (
        /\b(?:find_one|find_records|find_relations|find_relation_by_id|find_in_tx|find_one_in_tx|find_relations_in_tx|find_relation_by_id_in_tx)\s*\(/.test(
          op.noStrings
        )
      ) {
        pkgIssues.push({
          code: "AGG_OPERATOR_DIRECT_DB_BYPASS",
          detail: `${pkg}/${op.f} directly queries storage instead of delegating through single authoritative aggregation engine (${ownerFile || "agg_common.mbt"})`,
        });
      }
      const callsSharedFull =
        /\b(?:compute_agg_full_summary|compute_agg_full|execute_sum_full)\b/.test(
          op.noStrings
        );
      const callsSharedInc =
        /\b(?:compute_agg_incremental_step|compute_agg_delta|execute_sum_incremental)\b/.test(
          op.noStrings
        );
      if (!callsSharedFull || !callsSharedInc) {
        pkgIssues.push({
          code: "AGG_OPERATOR_MISSING_SHARED_ENGINE",
          detail: `${pkg}/${op.f} must delegate both full and incremental execution to the shared aggregation engine`,
        });
      }
    }

    // Structural single-authority invariant for InlineFkHost planning & incremental execution
    // (closes D-C6-01 internal bool-vs-numeric fork drift + Cycle 7 EXP-C7-6/7 variants):
    // 1. Exactly ONE non-target-resolver, non-step-executor function across `src/computations`
    //    may route InlineFkHost host/target event relevance (`event.record_name == host_entity`).
    // 2. Exactly ONE incremental execution function may match `AggRelationBinding::InlineFkHost`,
    //    and it must not carry a boolean-only bypass flag or skip the authoritative PK lookup.
    if (ownerFile) {
      const ownerEntry = prodFiles.find((pf) => pf.f === ownerFile);
      const ownerFns = ownerEntry ? ownerEntry.fns : [];
      const inlineHostPlanners = ownerFns.filter(
        (fn) =>
          /\bevent\.record_name\s*==\s*(?:host_entity|logical_host)\b/.test(
            fn.body
          ) &&
          !/->\s*Array\[String\]/.test(fn.sig) &&
          !/->\s*AggIncrementalStep\b/.test(fn.sig)
      );
      if (inlineHostPlanners.length !== 1) {
        pkgIssues.push({
          code: "SINGLE_INLINE_FK_HOST_PLANNER",
          detail: `${pkg}/${ownerFile} must have exactly 1 authoritative InlineFkHost planner routing host/target events (shared by numeric & bool agg), found ${inlineHostPlanners.length}: [${inlineHostPlanners.map((x) => x.name).join(", ")}]`,
        });
      }

      const inlineHostIncFns = ownerFns.filter(
        (fn) =>
          !fn.name.startsWith("plan_") &&
          /\bAggRelationBinding::InlineFkHost\b/.test(fn.body) &&
          (/incremental|delta/.test(fn.name) ||
            /\b(?:AggIncrementalStep|AggDelta|IncrementalResult|ExactSingle|FullRecomputeFallback)\b/.test(
              fn.sig + "\n" + fn.body
            ))
      );
      if (inlineHostIncFns.length !== 1) {
        pkgIssues.push({
          code: "SINGLE_INLINE_FK_HOST_EXECUTION",
          detail: `${pkg}/${ownerFile} must have exactly 1 authoritative incremental InlineFkHost execution function, found ${inlineHostIncFns.length}: [${inlineHostIncFns.map((x) => x.name).join(", ")}]`,
        });
      } else {
        const incFn = inlineHostIncFns[0];
        if (
          /\b(?:BoolAggMode|[a-z0-9_]*inline_host_target[a-z0-9_]*|is_bool[a-z0-9_]*|bool_mode[a-z0-9_]*)\b/.test(
            incFn.sig
          )
        ) {
          pkgIssues.push({
            code: "SINGLE_INLINE_FK_HOST_EXECUTION",
            detail: `${pkg}/${ownerFile} function ${incFn.name} must not branch on boolean-only flags for InlineFkHost execution`,
          });
        }
        const hostArmMatch = incFn.body.match(
          /AggRelationBinding::InlineFkHost\b([\s\S]*?)AggRelationBinding::JoinTableLink\b/
        );
        if (
          hostArmMatch &&
          /event\.record_name\s*==\s*target_entity[\s\S]{0,400}AggIncrementalStep::Transitions\b/.test(
            hostArmMatch[1]
          )
        ) {
          pkgIssues.push({
            code: "SINGLE_INLINE_FK_HOST_EXECUTION",
            detail: `${pkg}/${ownerFile} function ${incFn.name} contains a target-snapshot Transitions bypass inside InlineFkHost instead of the unified ExactSingle PK lookup`,
          });
        }
      }
    }

    // Structural D-01 invariant for all `impl @runtime.ComputationHandle` structs in
    // `src/computations` (closes D-C17-01 Handle in-memory transactional state drift):
    // 1. Structurally discover every type implementing `@runtime.ComputationHandle`.
    // 2. Reject any non-exempt Handle field (exempt: pure observation `ExecutionTrace`
    //    and construction-time `ComputationCallbacks`) that:
    //    - is declared `mut`,
    //    - wraps `Ref[...]` directly or transitively,
    //    - transitively references any local struct with a `mut` field or `Map`/`HashMap`/`HashSet`/`Set`,
    //    - declares a nested mutable container (e.g. `Map[_, Map[...]]`, `Array[Map[...]]`),
    //    - uses a `Map`/`HashMap`/`HashSet`/`Set` field in any non-read-only way (mutation,
    //      aliasing, destructuring, or passing to helper functions), or
    //    - mutates an `Array`/`FixedArray` field (directly, via alias/destructuring, or via
    //      a mutating helper function).
    const discoveredHandleTypes = new Set();
    for (const pf of prodFiles) {
      const implRe = /\bimpl\s+(?:@runtime\.)?ComputationHandle\s+for\s+([A-Z][A-Za-z0-9_]*)\b/g;
      for (const m of pf.noStrings.matchAll(implRe)) {
        discoveredHandleTypes.add(m[1]);
      }
    }
    if (discoveredHandleTypes.size === 0) {
      pkgIssues.push({
        code: "D01_NO_COMPUTATION_HANDLES",
        detail: `${pkg} must declare at least one impl @runtime.ComputationHandle struct`,
      });
    }

    const declByName = new Map();
    for (const d of pkgDecls) {
      declByName.set(d.name, d);
    }

    const hasNestedMutableContainer = (typeExpr) => {
      const containerRe = /\b(?:Map|HashMap|HashSet|Set|Array|FixedArray|Ref)\s*\[/g;
      let m;
      while ((m = containerRe.exec(typeExpr)) !== null) {
        let depth = 1;
        let idx = m.index + m[0].length;
        const startInner = idx;
        while (idx < typeExpr.length && depth > 0) {
          if (typeExpr[idx] === "[") depth++;
          else if (typeExpr[idx] === "]") depth--;
          idx++;
        }
        const inner = typeExpr.slice(startInner, Math.max(startInner, idx - 1));
        if (/\b(?:Map|HashMap|HashSet|Set|Array|FixedArray|Ref)\s*\[/.test(inner)) {
          return true;
        }
      }
      return false;
    };

    const MUTATOR_METHOD_RE_SRC =
      "(?:set|remove|clear|push|pop|append|drain|insert|add|retain|resize|truncate|swap|reverse|sort|sort_by|sort_by_key|fill|set_with|update|unsafe_set)";
    const READONLY_MAP_METHOD_RE =
      /^\s*\.\s*(?:get|contains|length|is_empty|each|eachi|iter|iter2|keys|values)\s*\(/;

    // Precompute parameter names mutated inside every top-level helper function in src/computations
    const fnMutatedParamPositions = new Map();
    for (const pf of prodFiles) {
      for (const fn of pf.fns) {
        const paramStart = fn.sig.indexOf("(");
        const paramEnd = fn.sig.lastIndexOf(")");
        if (paramStart < 0 || paramEnd <= paramStart) continue;
        const rawParams = fn.sig.slice(paramStart + 1, paramEnd);
        const params = [];
        let cur = "";
        let pDepth = 0;
        for (const ch of rawParams) {
          if (ch === "[" || ch === "(" || ch === "{") pDepth++;
          else if (ch === "]" || ch === ")" || ch === "}") pDepth--;
          if (ch === "," && pDepth === 0) {
            if (cur.trim()) params.push(cur.trim());
            cur = "";
          } else {
            cur += ch;
          }
        }
        if (cur.trim()) params.push(cur.trim());
        const mutatedIndices = new Set();
        params.forEach((p, idx) => {
          const pm = p.match(/^([a-zA-Z_][a-zA-Z0-9_]*)~?\s*:/);
          if (!pm) return;
          const pname = pm[1];
          const mutRe = new RegExp(
            `\\b${pname}\\s*(?:\\.\\s*${MUTATOR_METHOD_RE_SRC}\\s*\\(|\\[[^\\]]+\\]\\s*=)`
          );
          if (mutRe.test(fn.body)) {
            mutatedIndices.add(idx);
          }
        });
        if (mutatedIndices.size > 0) {
          fnMutatedParamPositions.set(fn.name, mutatedIndices);
        }
      }
    }

    const extractCodeBlocks = (cleanSrc) => {
      const blocks = [];
      const lines = cleanSrc.split("\n");
      let i = 0;
      let depth = 0;
      while (i < lines.length) {
        const trimmed = lines[i].trim();
        if (
          depth === 0 &&
          /^(?:(?:pub(?:\([^)]*\))?|priv)\s+)?(?:(?:async\s+)?fn\b|impl\b)/.test(trimmed)
        ) {
          let text = "";
          let braceDepth = 0;
          let sawBrace = false;
          let j = i;
          while (j < lines.length) {
            const l = lines[j];
            text += l + "\n";
            for (const ch of l) {
              if (ch === "{") {
                braceDepth++;
                sawBrace = true;
              } else if (ch === "}") {
                braceDepth--;
              }
            }
            j++;
            if (sawBrace && braceDepth <= 0) break;
          }
          blocks.push(text);
          i = j;
          continue;
        }
        for (const ch of lines[i]) {
          if (ch === "{") depth++;
          else if (ch === "}") depth = Math.max(0, depth - 1);
        }
        i++;
      }
      return blocks;
    };

    const allProdBlocks = prodFiles.flatMap((pf) =>
      extractCodeBlocks(pf.noStrings).map((block) => ({ file: pf.f, block }))
    );

    for (const handleName of [...discoveredHandleTypes].sort()) {
      const hDecl = declByName.get(handleName);
      if (!hDecl || hDecl.kind !== "struct") {
        pkgIssues.push({
          code: "D01_UNKNOWN_HANDLE_STRUCT",
          detail: `${pkg} implements @runtime.ComputationHandle for '${handleName}' but its struct declaration could not be resolved`,
        });
        continue;
      }

      for (const field of hDecl.fields) {
        const tExpr = field.typeExpr.trim();
        if (/^(?:ExecutionTrace|ComputationCallbacks)\??$/.test(tExpr)) {
          continue;
        }

        if (field.isMut) {
          pkgIssues.push({
            code: "D01_HANDLE_MUTABLE_FIELD",
            detail: `${pkg}/${hDecl.fileName}:${hDecl.line} handle ${handleName}.${field.name} declares mutable field in violation of D-01`,
          });
        }

        if (/\bRef\s*\[/.test(tExpr)) {
          pkgIssues.push({
            code: "D01_HANDLE_REF_FIELD",
            detail: `${pkg}/${hDecl.fileName}:${hDecl.line} handle ${handleName}.${field.name} holds Ref[...] in violation of D-01`,
          });
        }

        if (hasNestedMutableContainer(tExpr)) {
          pkgIssues.push({
            code: "D01_HANDLE_NESTED_MUTABLE_CONTAINER",
            detail: `${pkg}/${hDecl.fileName}:${hDecl.line} handle ${handleName}.${field.name} (${tExpr}) holds a nested mutable container in violation of D-01`,
          });
        }

        // Transitive local type inspection
        const visited = new Set();
        const queue = [...(tExpr.match(/\b[A-Z][A-Za-z0-9_]*\b/g) || [])];
        let reachesLocalArrayStruct = false;
        while (queue.length > 0) {
          const tok = queue.pop();
          if (visited.has(tok)) continue;
          visited.add(tok);
          const subDecl = declByName.get(tok);
          if (!subDecl) continue;
          for (const sf of subDecl.fields) {
            if (subDecl.kind === "struct" && sf.isMut) {
              pkgIssues.push({
                code: "D01_HANDLE_MUTABLE_SUBSTRUCT",
                detail: `${pkg}/${hDecl.fileName}:${hDecl.line} handle ${handleName}.${field.name} transitively holds mutable struct field ${subDecl.name}.${sf.name} in violation of D-01`,
              });
            }
            if (/\bRef\s*\[/.test(sf.typeExpr)) {
              pkgIssues.push({
                code: "D01_HANDLE_REF_FIELD",
                detail: `${pkg}/${hDecl.fileName}:${hDecl.line} handle ${handleName}.${field.name} transitively holds Ref[...] in ${subDecl.name}.${sf.name} in violation of D-01`,
              });
            }
            if (/\b(?:Map|HashMap|HashSet|Set)\s*\[/.test(sf.typeExpr)) {
              pkgIssues.push({
                code: "D01_HANDLE_NESTED_MUTABLE_CONTAINER",
                detail: `${pkg}/${hDecl.fileName}:${hDecl.line} handle ${handleName}.${field.name} transitively wraps mutable map/set container ${subDecl.name}.${sf.name} (${sf.typeExpr}) in violation of D-01`,
              });
            }
            if (subDecl.kind === "struct" && /\b(?:Array|FixedArray)\s*\[/.test(sf.typeExpr)) {
              reachesLocalArrayStruct = true;
            }
            for (const subTok of sf.typeExpr.match(/\b[A-Z][A-Za-z0-9_]*\b/g) || []) {
              if (!visited.has(subTok)) queue.push(subTok);
            }
          }
        }

        const isMapLike = /\b(?:Map|HashMap|HashSet|Set)\s*\[/.test(tExpr);
        const isArrayLike =
          /\b(?:Array|FixedArray)\s*\[/.test(tExpr) || reachesLocalArrayStruct;

        if (isMapLike) {
          // Any Map/HashMap/HashSet/Set field on a Handle must be strictly read-only at runtime:
          // every dot-access `.<field>` must be immediately followed by a read-only lookup method,
          // and the field must never be destructured out of a Handle value.
          const dotRe = new RegExp(`\\.\\s*${field.name}\\b`, "g");
          const destructRe = new RegExp(
            `(?:\\blet\\s*\\{[^}]*\\b${field.name}\\b[^}]*\\}\\s*=|\\{[^}]*\\b${field.name}\\b[^}]*\\}\\s*=>)`
          );
          for (const pf of prodFiles) {
            for (const m of pf.noStrings.matchAll(dotRe)) {
              const tail = pf.noStrings.slice(m.index + m[0].length);
              if (!READONLY_MAP_METHOD_RE.test(tail)) {
                pkgIssues.push({
                  code: "D01_HANDLE_RUNTIME_MUTATED_CONTAINER",
                  detail: `${pkg}/${pf.f} accesses handle map/set field ${handleName}.${field.name} outside strict read-only lookup (potential runtime mutation/aliasing in violation of D-01)`,
                });
                break;
              }
            }
            if (destructRe.test(pf.noStrings)) {
              pkgIssues.push({
                code: "D01_HANDLE_RUNTIME_MUTATED_CONTAINER",
                detail: `${pkg}/${pf.f} destructures handle map/set field ${handleName}.${field.name} (potential runtime mutation in violation of D-01)`,
              });
            }
          }
        } else if (isArrayLike) {
          // Array/FixedArray config fields on Handles must never be mutated at runtime
          // (directly, via local alias/destructuring, or via passing to a mutating helper).
          const directMutRe = new RegExp(
            `\\.\\s*${field.name}\\s*(?:\\.\\s*${MUTATOR_METHOD_RE_SRC}\\s*\\(|\\[[^\\]]+\\]\\s*=)`
          );
          const aliasRe = new RegExp(
            `\\blet\\s+(?:mut\\s+)?([a-zA-Z_][a-zA-Z0-9_]*)\\s*=[^\\n;]*\\.\\s*${field.name}\\b`,
            "g"
          );
          const destructRe = new RegExp(
            `(?:\\blet\\s*\\{[^}]*\\b${field.name}(?:\\s*:\\s*([a-zA-Z_][a-zA-Z0-9_]*))?[^}]*\\}\\s*=|\\{[^}]*\\b${field.name}(?:\\s*:\\s*([a-zA-Z_][a-zA-Z0-9_]*))?[^}]*\\}\\s*=>)`,
            "g"
          );
          for (const { file, block } of allProdBlocks) {
            if (directMutRe.test(block)) {
              pkgIssues.push({
                code: "D01_HANDLE_RUNTIME_MUTATED_CONTAINER",
                detail: `${pkg}/${file} mutates handle array field ${handleName}.${field.name} at runtime in violation of D-01`,
              });
              break;
            }
            const aliases = new Set();
            for (const am of block.matchAll(aliasRe)) aliases.add(am[1]);
            for (const dm of block.matchAll(destructRe)) {
              aliases.add(dm[1] || dm[2] || field.name);
            }
            let aliasMutated = false;
            for (const alias of aliases) {
              const aMutRe = new RegExp(
                `\\b${alias}\\s*(?:\\.\\s*${MUTATOR_METHOD_RE_SRC}\\s*\\(|\\[[^\\]]+\\]\\s*=)`
              );
              if (aMutRe.test(block)) {
                aliasMutated = true;
                break;
              }
            }
            if (aliasMutated) {
              pkgIssues.push({
                code: "D01_HANDLE_RUNTIME_MUTATED_CONTAINER",
                detail: `${pkg}/${file} mutates handle array field ${handleName}.${field.name} via local alias/destructuring in violation of D-01`,
              });
              break;
            }
            // Check calls to local helpers that mutate the corresponding parameter
            for (const [fnName, mutIdxs] of fnMutatedParamPositions.entries()) {
              const escaped = fnName.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
              const callRe = new RegExp(`\\b${escaped}\\s*\\(([^)]*)\\)`, "g");
              let passedToMutator = false;
              for (const cm of block.matchAll(callRe)) {
                const args = cm[1].split(",");
                for (const idx of mutIdxs) {
                  if (
                    idx < args.length &&
                    new RegExp(`\\.\\s*${field.name}\\b`).test(args[idx])
                  ) {
                    passedToMutator = true;
                    break;
                  }
                }
                if (passedToMutator) break;
              }
              if (passedToMutator) {
                pkgIssues.push({
                  code: "D01_HANDLE_RUNTIME_MUTATED_CONTAINER",
                  detail: `${pkg}/${file} passes handle array field ${handleName}.${field.name} to mutating helper '${fnName}' in violation of D-01`,
                });
                break;
              }
            }
          }
        }
      }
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

// Parallel worktree exclusive write boundary check
let writeBoundary = { checked: false };
if (!skipWriteBoundary) {
  const wbT0 = performance.now();
  try {
    let effectiveBase = null;
    for (const candidate of [baseRef, "main", "HEAD"]) {
      try {
        effectiveBase = execFileSync("git", ["merge-base", candidate, "HEAD"], {
          cwd: repoRoot,
          encoding: "utf8",
          stdio: ["ignore", "pipe", "ignore"],
        }).trim();
        if (effectiveBase) break;
      } catch {
        // try next fallback
      }
    }
    const changedSet = new Set();
    if (effectiveBase) {
      const diffOut = execFileSync("git", ["diff", "--name-only", `${effectiveBase}..HEAD`], {
        cwd: repoRoot,
        encoding: "utf8",
      });
      for (const line of diffOut.split("\n")) {
        const p = line.trim();
        if (p) changedSet.add(p);
      }
    }
    const statusOut = execFileSync("git", ["status", "--porcelain", "-uall"], {
      cwd: repoRoot,
      encoding: "utf8",
    });
    for (const line of statusOut.split("\n")) {
      if (!line.trim()) continue;
      let p = line.slice(3).trim();
      if (p.includes(" -> ")) p = p.split(" -> ").pop().trim();
      if (p.startsWith('"') && p.endsWith('"')) p = p.slice(1, -1);
      if (p) changedSet.add(p);
    }
    const changedFiles = [...changedSet].sort();
    const violations = changedFiles.filter(
      (p) =>
        !p.startsWith("src/computations/") &&
        !p.startsWith("docs/axiom-computations-full/")
    );
    writeBoundary = {
      checked: true,
      baseRef,
      mergeBase: effectiveBase,
      changedCount: changedFiles.length,
      violations,
      elapsedMs: Number((performance.now() - wbT0).toFixed(2)),
    };
    if (violations.length > 0) {
      for (const v of violations) {
        failed.push({
          member: "git:write-boundary",
          code: "WRITE_BOUNDARY_VIOLATION",
          detail: `File outside Q-04 exclusive write boundary (src/computations/** or docs/axiom-computations-full/**): ${v}`,
        });
      }
    } else {
      passed.push("git:write-boundary");
    }
  } catch (err) {
    writeBoundary = {
      checked: true,
      error: String(err.message || err),
      elapsedMs: Number((performance.now() - wbT0).toFixed(2)),
    };
    failed.push({
      member: "git:write-boundary",
      code: "WRITE_BOUNDARY_CHECK_FAILED",
      detail: `Failed to evaluate git write boundary: ${err.message}`,
    });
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
  perMemberMs,
  medianPkgMs: Number(median(pkgLatencies).toFixed(2)),
  writeBoundary,
  pgIsolation,
  elapsedMs: Number((performance.now() - t0).toFixed(2)),
};

console.log(JSON.stringify(report, null, 2));
if (failed.length > 0 || unknown.length > 0) {
  process.exit(1);
}
