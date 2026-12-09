#!/usr/bin/env node
/**
 * Q-08 (axiom-facade-and-parity) structural, hygiene, safety, and toolchain gate verifier.
 *
 * Usage:
 *   node docs/axiom-facade-and-parity/reference/check_q08_gates.mjs [repo_dir] [--skip-toolchain] [--skip-pg] [--json]
 *
 * Gates:
 *   G1: Workspace formatting (moon fmt --check) & .mbti zero-drift / native-vs-js parity
 *   G2: Multi-target typecheck (--deny-warn native/js) & src/core wasm-gc check+test
 *   G3: Top-level @axiom facade coverage across all 8 subpackages (authoritative from src/*\/moon.pkg)
 *   G4: Full-repo .mbti internal symbol leakage audit across all 8 subpackages (unknown -> fail)
 *   G5: Perceus static cycle check, FFI boundary (driver-only), zero @delta/@facet dependency
 *   G6: README.md / src/README.mbt.md symlinks & all `mbt check` blocks discovered by moon test
 *   G7: PostgreSQL 55439 safety (no 5432 hardcoding, zero orphan test DBs for repo) & roadmap untouched
 */

import fs from "node:fs";
import path from "node:path";
import { spawnSync } from "node:child_process";

const TOOLCHAIN_PATH = [
  `${process.env.HOME}/.moon/bin`,
  "/Users/camus/.nvm/versions/node/v26.11.1/bin",
  "/opt/homebrew/opt/libpq/bin",
  "/opt/homebrew/bin",
  process.env.PATH || "",
].join(":");

const ENV = {
  ...process.env,
  PATH: TOOLCHAIN_PATH,
  AXIOM_PG_HOST: process.env.AXIOM_PG_HOST || "127.0.0.1",
  AXIOM_PG_PORT: process.env.AXIOM_PG_PORT || "55439",
  AXIOM_PG_USER: process.env.AXIOM_PG_USER || "axiom",
  AXIOM_PG_PASSWORD: process.env.AXIOM_PG_PASSWORD || "axiom",
  AXIOM_PG_DB: process.env.AXIOM_PG_DB || "axiom_default",
};
ENV.AXIOM_PG_URL =
  process.env.AXIOM_PG_URL ||
  `postgresql://${ENV.AXIOM_PG_USER}:${ENV.AXIOM_PG_PASSWORD}@${ENV.AXIOM_PG_HOST}:${ENV.AXIOM_PG_PORT}/${ENV.AXIOM_PG_DB}`;

const EXPECTED_SUBPACKAGES = [
  "core",
  "driver",
  "storage",
  "runtime",
  "computations",
  "activity",
  "async_computations",
  "migration",
];

// Required root @axiom facade symbols spanning all 8 subpackages.
const REQUIRED_FACADE_SYMBOLS = {
  core: [
    "Schema",
    "Entity",
    "Property",
    "Relation",
    "RealDictionary",
    "EventSource",
    "BoolExp",
    "MatchOp",
    "Interaction",
    "Action",
    "SchemaError",
  ],
  driver: [
    "SqliteDriver",
    "PostgresDriver",
    "SqlValue",
    "DriverError",
    "DatabaseDriver",
    "IsolationLevel",
  ],
  storage: [
    "ERStorage",
    "MatchExp",
    "AttributeQuery",
    "Modifier",
    "Record",
    "StorageError",
  ],
  runtime: [
    "Controller",
    "ControllerConfig",
    "InteractionContext",
    "DispatchOptions",
    "DispatchResult",
    "ManualClock",
    "SystemClock",
    "Clock",
    "RuntimeError",
  ],
  computations: [
    "builtin_computation_registry",
    "register_builtin_computations_on_controller",
    "ComputationCallbacks",
    "ExecutionTraceBook",
  ],
  activity: [
    "Activity",
    "ActivityGroup",
    "Gateway",
    "Transfer",
    "ActivityManager",
    "ActivityCall",
    "ActivityError",
    "ActivityStateError",
  ],
  async_computations: [
    "AsyncComputationEngine",
    "AsyncComputationDef",
    "AsyncComputeOutcome",
    "AsyncReturnApplyResult",
    "AsyncReturnOutcome",
    "AsyncTaskStatus",
    "AsyncError",
  ],
  migration: [
    "MigrationEngine",
    "MigrationDiff",
    "MigrationOptions",
    "SetupMigrationOptions",
    "MigrationError",
    "approve_migration_diff",
  ],
};

// Explicitly allowed public top-level values/functions per subpackage that are legitimate public API
// even when not called by another subpackage's non-test production code.
// Any top-level `pub fn`/`pub let` NOT in (facade re-export | cross-pkg prod | this map) is flagged as LEAKED_INTERNAL.
const ALLOWED_PUBLIC_TOP_LEVEL_VALUES = {
  core: new Set([
    "hard_deletion_property_name",
    "interaction_event_entity_name",
    "is_reserved_property_type_name",
    "is_valid_dotted_path",
    "is_valid_identifier",
    "is_valid_namespaced_identifier",
  ]),
  driver: new Set([
    "current_time_ms",
    "get_env",
    "test_pg_base_url",
    "test_pg_wt_hash",
    "validate_test_pg_url",
    "with_isolated_pg_db",
    "with_transaction",
  ]),
  storage: new Set([
    "bool_exp_to_match_exp",
    "compile_managed_constraint_ddl",
    "dispatch_idempotency_table_name",
    "managed_identity_index_name",
    "managed_non_null_check_name",
    "managed_unique_index_name",
    "merged_type_column_name",
    "postgres_id_sequence_name",
    "real_dictionary_table_name",
  ]),
  runtime: new Set([
    "clock_tick_event_record_name",
    "computation_spec_kind_key",
    "is_post_commit_phase_complete",
    "real_dictionary_table_name",
  ]),
  computations: new Set([
    "build_computation_handle",
    "builtin_computation_registry",
    "register_builtin_computations",
    "register_builtin_computations_on_controller",
  ]),
  activity: new Set([
    "activity_entity_name",
    "activity_interaction_relation_name",
    "classify_runtime_error",
    "extract_activity_id",
    "find_activity_events",
    "find_activity_events_in_condition",
    "scoped_interaction_name",
    "with_activity_id",
  ]),
  async_computations: new Set([
    "bounded_async_index_name",
    "resolve_task_table_name",
  ]),
  migration: new Set([
    "all_migration_fault_points",
    "approve_migration_diff",
    "build_migration_manifest",
    "compute_migration_diff_hash",
    "declare_migration_compatibility",
    "discard_unfinished_migration_run",
    "introspect_database_catalog",
    "list_migration_runs",
    "load_latest_migration_run",
    "load_migration_manifest",
    "load_unfinished_migration_run",
    "migration_manifest_table_name",
    "save_migration_manifest",
  ]),
};

// Explicitly forbidden legacy / internal leaked symbols that MUST NOT appear in pkg.generated.mbti.
const FORBIDDEN_LEAKED_SYMBOLS = [
  "driver:open_postgres_placeholder",
  "driver:classify_postgres_error",
  "runtime:dispatch_idempotency_table_name",
  "runtime:is_bt_savepoint_retryable_error",
  "runtime:is_require_serializable_retry",
  "runtime:is_retryable_runtime_error",
  "runtime:serialize_payload_json",
  "activity:activity_condition_name",
  "activity:activity_interaction_relation",
  "activity:activity_state_entity",
  "activity:interaction_event_entity",
  "activity:encode_activity_state_error",
  "activity:decode_activity_state_error",
  "async_computations:resolve_freshness_key",
  "migration:canonical_sqlite_column_type",
  "migration:strip_column_constraint_clauses",
  "migration:postgres_type_lookup_name",
  "migration:resolve_pg_regtype",
  "migration:fault_injected_sqlstate",
  "migration:extract_fault_injected_driver_error",
];

function runCmd(cmd, args, cwd, extraEnv = {}) {
  const start = Date.now();
  const res = spawnSync(cmd, args, {
    cwd,
    env: { ...ENV, ...extraEnv },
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

function fnv1a32Hex(str) {
  let h = 0x811c9dc5;
  for (let i = 0; i < str.length; i++) {
    h ^= str.charCodeAt(i);
    h = Math.imul(h, 0x01000193) >>> 0;
  }
  return h.toString(16).padStart(8, "0");
}

function listFilesRecursive(dir, filterFn) {
  const out = [];
  if (!fs.existsSync(dir)) return out;
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) {
      out.push(...listFilesRecursive(full, filterFn));
    } else if (!filterFn || filterFn(full)) {
      out.push(full);
    }
  }
  return out;
}

function discoverSubpackages(repoDir) {
  const srcDir = path.join(repoDir, "src");
  const found = [];
  for (const entry of fs.readdirSync(srcDir, { withFileTypes: true })) {
    if (entry.isDirectory()) {
      const pkgFile = path.join(srcDir, entry.name, "moon.pkg");
      if (fs.existsSync(pkgFile)) {
        found.push(entry.name);
      }
    }
  }
  found.sort();
  return found;
}

function parseTopLevelValues(mbtiContent) {
  const syms = [];
  for (const line of mbtiContent.split("\n")) {
    const m = line.match(/^pub (?:async )?(?:fn(?:\[[^\]]+\])?|let|const)\s+([a-zA-Z0-9_]+)\b/);
    if (m && !line.includes("::")) {
      syms.push(m[1]);
    }
  }
  return syms;
}

function parseRootFacadeExports(mbtiContent) {
  const symbols = new Set();
  const pkgsImported = new Set();
  const byPkg = {};
  for (const line of mbtiContent.split("\n")) {
    const imp = line.match(/^\s*"fluxionlab\/axiom\/([a-z0-9_]+)"/);
    if (imp) pkgsImported.add(imp[1]);

    const usingM = line.match(/^pub using @([a-z0-9_]+)\s*\{([^}]+)\}/);
    if (usingM) {
      const pkg = usingM[1];
      byPkg[pkg] = byPkg[pkg] || new Set();
      for (const raw of usingM[2].split(",")) {
        const cleaned = raw.trim().replace(/^(?:type|trait)\s+/, "").trim();
        if (cleaned) {
          symbols.add(cleaned);
          byPkg[pkg].add(cleaned);
        }
      }
    }

    const valM = line.match(/^pub (?:async )?(?:fn(?:\[[^\]]+\])?|let)\s+([a-zA-Z0-9_]+)\b/);
    if (valM && !line.includes("::")) {
      symbols.add(valM[1]);
    }

    const typeAliasM = line.match(/^pub type\s+([A-Za-z0-9_]+)\s*=\s*@([a-z0-9_]+)\.([A-Za-z0-9_]+)/);
    if (typeAliasM) {
      symbols.add(typeAliasM[1]);
      byPkg[typeAliasM[2]] = byPkg[typeAliasM[2]] || new Set();
      byPkg[typeAliasM[2]].add(typeAliasM[1]);
      byPkg[typeAliasM[2]].add(typeAliasM[3]);
    }
  }
  return { symbols, pkgsImported, byPkg };
}

function checkG1(repoDir, skipToolchain) {
  if (skipToolchain) {
    return { id: "G1", name: "Format & .mbti zero-drift", status: "SKIPPED", detail: "--skip-toolchain" };
  }
  const t0 = Date.now();
  const fmt = runCmd("moon", ["fmt", "--check"], repoDir);
  if (fmt.status !== 0) {
    return { id: "G1", name: "Format & .mbti zero-drift", status: "FAIL", durationMs: Date.now() - t0, detail: `moon fmt --check failed:\n${fmt.stdout}\n${fmt.stderr}` };
  }
  const info = runCmd("moon", ["info"], repoDir);
  if (info.status !== 0) {
    return { id: "G1", name: "Format & .mbti zero-drift", status: "FAIL", durationMs: Date.now() - t0, detail: `moon info failed:\n${info.stdout}\n${info.stderr}` };
  }
  const st = runCmd("git", ["status", "--porcelain", "--", "src/*.mbti", "src/**/*.mbti"], repoDir);
  if (st.stdout.trim().length > 0) {
    return { id: "G1", name: "Format & .mbti zero-drift", status: "FAIL", durationMs: Date.now() - t0, detail: `.mbti files out of date:\n${st.stdout}` };
  }
  const infoJs = runCmd("moon", ["info", "--target", "js"], repoDir);
  const combined = `${infoJs.stdout}\n${infoJs.stderr}`;
  if (infoJs.status !== 0 || /has (diverging|requested) interfaces|^\+\+\+ |^--- /m.test(combined)) {
    return { id: "G1", name: "Format & .mbti zero-drift", status: "FAIL", durationMs: Date.now() - t0, detail: `native vs js .mbti divergence:\n${combined}` };
  }
  const st2 = runCmd("git", ["status", "--porcelain", "--", "src/*.mbti", "src/**/*.mbti"], repoDir);
  if (st2.stdout.trim().length > 0) {
    return { id: "G1", name: "Format & .mbti zero-drift", status: "FAIL", durationMs: Date.now() - t0, detail: `moon info --target js modified .mbti:\n${st2.stdout}` };
  }
  return { id: "G1", name: "Format & .mbti zero-drift", status: "PASS", durationMs: Date.now() - t0, detail: "moon fmt --check, moon info, and native/js .mbti parity clean" };
}

function checkG2(repoDir, skipToolchain) {
  if (skipToolchain) {
    return { id: "G2", name: "Multi-target --deny-warn & core wasm-gc", status: "SKIPPED", detail: "--skip-toolchain" };
  }
  const t0 = Date.now();
  const checks = [
    ["check native", ["check", "--deny-warn", "--target", "native"]],
    ["check js", ["check", "--deny-warn", "--target", "js"]],
    ["check wasm-gc core", ["check", "--deny-warn", "--target", "wasm-gc", "./src/core"]],
    ["test wasm-gc core", ["test", "--target", "wasm-gc", "./src/core"]],
  ];
  for (const [label, args] of checks) {
    const r = runCmd("moon", args, repoDir);
    if (r.status !== 0) {
      return { id: "G2", name: "Multi-target --deny-warn & core wasm-gc", status: "FAIL", durationMs: Date.now() - t0, detail: `${label} failed:\n${r.stdout}\n${r.stderr}` };
    }
  }
  return { id: "G2", name: "Multi-target --deny-warn & core wasm-gc", status: "PASS", durationMs: Date.now() - t0, detail: "native, js, and src/core wasm-gc checks+tests passed with 0 warnings" };
}

function checkG3(repoDir) {
  const t0 = Date.now();
  const discovered = discoverSubpackages(repoDir);
  const expectedSorted = [...EXPECTED_SUBPACKAGES].sort();
  const unknownPkgs = discovered.filter((p) => !expectedSorted.includes(p));
  const missingPkgs = expectedSorted.filter((p) => !discovered.includes(p));
  if (unknownPkgs.length > 0 || missingPkgs.length > 0) {
    return {
      id: "G3",
      name: "Top-level @axiom facade 8-subpackage coverage",
      status: unknownPkgs.length > 0 ? "UNKNOWN" : "FAIL",
      durationMs: Date.now() - t0,
      unknownCount: unknownPkgs.length,
      detail: `Subpackage population mismatch: unknown=[${unknownPkgs.join(",")}], missing=[${missingPkgs.join(",")}]`,
    };
  }

  const rootPkg = fs.readFileSync(path.join(repoDir, "src/moon.pkg"), "utf8");
  const rootMbti = fs.readFileSync(path.join(repoDir, "src/pkg.generated.mbti"), "utf8");
  const { symbols, pkgsImported } = parseRootFacadeExports(rootMbti);

  // Extract non-test import block in src/moon.pkg
  const missingImports = [];
  for (const pkg of EXPECTED_SUBPACKAGES) {
    if (!pkgsImported.has(pkg)) {
      missingImports.push(pkg);
    }
  }

  const missingSymbols = [];
  for (const [pkg, reqList] of Object.entries(REQUIRED_FACADE_SYMBOLS)) {
    for (const sym of reqList) {
      if (!symbols.has(sym)) {
        missingSymbols.push(`${pkg}:${sym}`);
      }
    }
  }

  const hasNonTestImport = (pkg) => {
    const blocks = rootPkg.split(/import\s*\{/);
    for (let i = 1; i < blocks.length; i++) {
      const endIdx = blocks[i].indexOf("}");
      const body = blocks[i].slice(0, endIdx);
      const after = blocks[i].slice(endIdx + 1, endIdx + 20);
      if (/^\s*for\s+"test"/.test(after)) continue;
      if (body.includes(`"fluxionlab/axiom/${pkg}"`)) return true;
    }
    return false;
  };
  const missingPkgFileImports = EXPECTED_SUBPACKAGES.filter((p) => !hasNonTestImport(p));

  const passed = missingImports.length === 0 && missingSymbols.length === 0 && missingPkgFileImports.length === 0;
  return {
    id: "G3",
    name: "Top-level @axiom facade 8-subpackage coverage",
    status: passed ? "PASS" : "FAIL",
    durationMs: Date.now() - t0,
    populationCount: Object.values(REQUIRED_FACADE_SYMBOLS).reduce((a, b) => a + b.length, 0),
    missingImports,
    missingPkgFileImports,
    missingSymbolsCount: missingSymbols.length,
    missingSymbols: missingSymbols.slice(0, 20),
    detail: passed
      ? `All 8 subpackages imported and ${Object.values(REQUIRED_FACADE_SYMBOLS).reduce((a, b) => a + b.length, 0)} required facade symbols exported`
      : `missingPkgFileImports=${missingPkgFileImports.length}, missingMbtiImports=${missingImports.length}, missingSymbols=${missingSymbols.length}`,
  };
}

function checkG4(repoDir) {
  const t0 = Date.now();
  const discovered = discoverSubpackages(repoDir);
  const rootMbti = fs.readFileSync(path.join(repoDir, "src/pkg.generated.mbti"), "utf8");
  const rootFacadeMbt = fs.existsSync(path.join(repoDir, "src/facade.mbt"))
    ? fs.readFileSync(path.join(repoDir, "src/facade.mbt"), "utf8")
    : "";
  const rootExported = parseRootFacadeExports(rootMbti).symbols;

  // Preload all non-test .mbt files by subpackage for fast cross-package prod reference lookup
  const prodFilesByPkg = {};
  for (const pkg of discovered) {
    const dir = path.join(repoDir, "src", pkg);
    prodFilesByPkg[pkg] = listFilesRecursive(dir, (f) => f.endsWith(".mbt") && !f.endsWith("_test.mbt") && !f.endsWith("_wbtest.mbt"))
      .map((f) => fs.readFileSync(f, "utf8"))
      .join("\n");
  }
  const rootProdFiles = fs
    .readdirSync(path.join(repoDir, "src"))
    .filter((f) => f.endsWith(".mbt") && !f.endsWith("_test.mbt") && !f.endsWith("_wbtest.mbt"))
    .map((f) => fs.readFileSync(path.join(repoDir, "src", f), "utf8"))
    .join("\n");

  let totalSymbols = 0;
  let unknownCount = 0;
  const leaked = [];
  const forbiddenPresent = [];
  const perPkgCounts = {};

  for (const pkg of discovered) {
    const mbtiPath = path.join(repoDir, "src", pkg, "pkg.generated.mbti");
    if (!fs.existsSync(mbtiPath)) {
      unknownCount++;
      continue;
    }
    const mbti = fs.readFileSync(mbtiPath, "utf8");
    const topVals = parseTopLevelValues(mbti);
    perPkgCounts[pkg] = { total: topVals.length, leaked: 0 };
    const allowedSet = ALLOWED_PUBLIC_TOP_LEVEL_VALUES[pkg];
    if (!allowedSet) {
      unknownCount += topVals.length || 1;
      continue;
    }

    for (const sym of topVals) {
      totalSymbols++;
      const qual = `${pkg}:${sym}`;
      if (FORBIDDEN_LEAKED_SYMBOLS.includes(qual)) {
        forbiddenPresent.push(qual);
      }

      const refRegex = new RegExp(`@${pkg}\\.${sym}\\b`);
      let usedCrossPkgProd = false;
      for (const otherPkg of discovered) {
        if (otherPkg === pkg) continue;
        if (refRegex.test(prodFilesByPkg[otherPkg])) {
          usedCrossPkgProd = true;
          break;
        }
      }
      const usedInRootProd = refRegex.test(rootProdFiles) || rootFacadeMbt.includes(sym) && rootExported.has(sym);
      const isAllowedPublic = allowedSet.has(sym);

      if (!usedCrossPkgProd && !usedInRootProd && !isAllowedPublic) {
        leaked.push(qual);
        perPkgCounts[pkg].leaked++;
      }
    }
  }

  const status = unknownCount > 0 ? "UNKNOWN" : leaked.length === 0 && forbiddenPresent.length === 0 ? "PASS" : "FAIL";
  return {
    id: "G4",
    name: "Full-repo .mbti internal symbol leakage audit",
    status,
    durationMs: Date.now() - t0,
    populationCount: totalSymbols,
    unknownCount,
    leakedCount: leaked.length,
    forbiddenCount: forbiddenPresent.length,
    leaked: leaked.slice(0, 30),
    forbiddenPresent,
    perPkgCounts,
    detail:
      status === "PASS"
        ? `Audited ${totalSymbols} top-level pub symbols across ${discovered.length} subpackages: 0 leaked, 0 forbidden, 0 unknown`
        : `Audited ${totalSymbols} symbols: leaked=${leaked.length}, forbidden=${forbiddenPresent.length}, unknown=${unknownCount}`,
  };
}

function checkG5(repoDir) {
  const t0 = Date.now();
  const issues = [];

  // 1. Zero dependency on delta or facet
  const moonMod = fs.readFileSync(path.join(repoDir, "moon.mod"), "utf8");
  if (/fluxionlab\/(delta|facet)/.test(moonMod)) {
    issues.push("moon.mod references forbidden fluxionlab/delta or fluxionlab/facet");
  }
  const pkgFiles = listFilesRecursive(path.join(repoDir, "src"), (f) => path.basename(f) === "moon.pkg");
  for (const pf of pkgFiles) {
    const content = fs.readFileSync(pf, "utf8");
    if (/fluxionlab\/(delta|facet)/.test(content)) {
      issues.push(`${path.relative(repoDir, pf)} references forbidden fluxionlab/delta or fluxionlab/facet`);
    }
  }

  // 2. Zero extern "C" / extern "js" outside src/driver/ & Perceus static cycle graph check
  const mbtFiles = listFilesRecursive(path.join(repoDir, "src"), (f) => f.endsWith(".mbt"));
  let prodFileCount = 0;
  const mutRefsByPkg = {}; // pkg -> Map<structName, Set<referencedTypeName>>
  for (const f of mbtFiles) {
    const rel = path.relative(repoDir, f);
    const content = fs.readFileSync(f, "utf8");
    const isTest = f.endsWith("_test.mbt") || f.endsWith("_wbtest.mbt");
    if (!rel.startsWith("src/driver/") && /^\s*(?:pub\s+)?extern\s+"(?:C|js)"/m.test(content)) {
      issues.push(`FFI extern declaration outside src/driver/: ${rel}`);
    }
    if (!isTest) {
      prodFileCount++;
      const pkgKey = path.dirname(rel);
      mutRefsByPkg[pkgKey] = mutRefsByPkg[pkgKey] || new Map();
      // 3. Static Perceus check: disallow global mutable Klass.instances registry & direct/mutual mutable/Ref struct cycles
      if (/Klass\.instances|KlassByName/.test(content)) {
        issues.push(`Forbidden legacy global registry reference in ${rel}`);
      }
      const structMatches = content.matchAll(/(?:pub(?:\([^)]*\))?\s+)?struct\s+([A-Z][A-Za-z0-9_]*)(?:\[[^\]]*\])?\s*\{([^}]*)\}/g);
      for (const sm of structMatches) {
        const sname = sm[1];
        const body = sm[2];
        const edges = mutRefsByPkg[pkgKey].get(sname) || new Set();
        for (const line of body.split("\n")) {
          const isMutOrRef = /\bmut\b/.test(line) || /\bRef\s*\[/.test(line);
          if (!isMutOrRef) continue;
          for (const tm of line.matchAll(/\b([A-Z][A-Za-z0-9_]*)\b/g)) {
            if (tm[1] !== "Ref" && tm[1] !== "Array" && tm[1] !== "Map" && tm[1] !== "Option" && tm[1] !== "String" && tm[1] !== "Int" && tm[1] !== "Int32" && tm[1] !== "Int64" && tm[1] !== "Bool" && tm[1] !== "Double" && tm[1] !== "Json") {
              edges.add(tm[1]);
            }
          }
        }
        mutRefsByPkg[pkgKey].set(sname, edges);
      }
    }
  }
  // Detect any cycle in the mutable/Ref struct reference graph per package (covers self-cycles & mutual cycles)
  for (const [pkgKey, graph] of Object.entries(mutRefsByPkg)) {
    const color = new Map(); // 0=unvisited, 1=visiting, 2=done
    const stack = [];
    const dfs = (u) => {
      color.set(u, 1);
      stack.push(u);
      const nexts = graph.get(u);
      if (nexts) {
        for (const v of nexts) {
          if (!graph.has(v)) continue;
          const c = color.get(v) || 0;
          if (c === 1) {
            const idx = stack.indexOf(v);
            issues.push(`Potential Perceus mutable/Ref struct cycle in ${pkgKey}: ${[...stack.slice(idx), v].join(" -> ")}`);
          } else if (c === 0) {
            dfs(v);
          }
        }
      }
      stack.pop();
      color.set(u, 2);
    };
    for (const node of graph.keys()) {
      if ((color.get(node) || 0) === 0) dfs(node);
    }
  }

  return {
    id: "G5",
    name: "Perceus static cycle, FFI boundary & zero-dep hygiene",
    status: issues.length === 0 ? "PASS" : "FAIL",
    durationMs: Date.now() - t0,
    populationCount: prodFileCount,
    issueCount: issues.length,
    issues,
    detail: issues.length === 0 ? `Scanned ${prodFileCount} production .mbt files: 0 FFI leaks, 0 external deps, 0 Perceus static cycles` : issues.join("; "),
  };
}

function checkG6(repoDir, skipToolchain) {
  const t0 = Date.now();
  const issues = [];

  const readmePath = path.join(repoDir, "README.mbt.md");
  const readmeLink = path.join(repoDir, "README.md");
  const srcReadmeLink = path.join(repoDir, "src/README.mbt.md");

  if (!fs.existsSync(readmePath)) {
    return { id: "G6", name: "README.mbt.md symlinks & executable mbt check discovery", status: "FAIL", durationMs: Date.now() - t0, detail: "README.mbt.md missing" };
  }
  if (!fs.existsSync(readmeLink) || !fs.lstatSync(readmeLink).isSymbolicLink() || fs.readlinkSync(readmeLink) !== "README.mbt.md") {
    issues.push("README.md must be a symlink pointing to README.mbt.md");
  }
  if (!fs.existsSync(srcReadmeLink) || !fs.lstatSync(srcReadmeLink).isSymbolicLink() || fs.readlinkSync(srcReadmeLink) !== "../README.mbt.md") {
    issues.push("src/README.mbt.md must be a symlink pointing to ../README.mbt.md so moon test discovers README mbt check blocks");
  }

  const md = fs.readFileSync(readmePath, "utf8");
  const fenceMatches = [...md.matchAll(/```mbt check\n([\s\S]*?)```/g)];
  const fenceCount = fenceMatches.length;
  let declaredTestsInFences = 0;
  for (const fm of fenceMatches) {
    const tests = [...fm[1].matchAll(/^\s*(?:async\s+)?test\b/gm)];
    declaredTestsInFences += tests.length;
  }

  if (fenceCount < 5 || declaredTestsInFences < 5) {
    issues.push(`Expected >= 5 executable mbt check blocks/tests in README.mbt.md (version, schema/dispatch, computations, activity, async+migration); found fences=${fenceCount}, tests=${declaredTestsInFences}`);
  }

  // Reject unexecuted ```moonbit / ```mbt (non-check) code fences in README.mbt.md
  const nonCheckFences = [...md.matchAll(/```(?:moonbit|mbt)(?!\s+check)\b/g)];
  if (nonCheckFences.length > 0) {
    issues.push(`Found ${nonCheckFences.length} non-executable \`\`\`moonbit/\`\`\`mbt fence(s) in README.mbt.md; use \`\`\`mbt check`);
  }

  // Verify README examples actually use the @axiom facade, not raw subpackage bypasses
  const usesSubpkgDirectly = /@(?:core|driver|storage|runtime|computations|activity|async_computations|migration)\./.test(
    fenceMatches.map((m) => m[1]).join("\n")
  );
  if (usesSubpkgDirectly) {
    issues.push("README.mbt.md mbt check blocks must use top-level @axiom facade rather than bypassing to internal subpackages");
  }

  let discoveredCount = 0;
  let unknownCount = 0;
  if (!skipToolchain && issues.length === 0) {
    const outline = runCmd("moon", ["test", "--target", "native", "--outline", "./src"], repoDir);
    if (outline.status !== 0) {
      issues.push(`moon test --outline failed: ${outline.stderr || outline.stdout}`);
    } else {
      const readmeLines = outline.stdout.split("\n").filter((l) => l.includes("README.mbt.md:"));
      discoveredCount = readmeLines.length;
      if (discoveredCount !== declaredTestsInFences) {
        unknownCount = Math.abs(declaredTestsInFences - discoveredCount);
        issues.push(`README.mbt.md mbt check test count mismatch: fences declare ${declaredTestsInFences} tests, moon test --outline discovered ${discoveredCount}`);
      }
    }
  }

  const status = unknownCount > 0 ? "UNKNOWN" : issues.length === 0 ? "PASS" : "FAIL";
  return {
    id: "G6",
    name: "README.mbt.md symlinks & executable mbt check discovery",
    status,
    durationMs: Date.now() - t0,
    fenceCount,
    declaredTestsInFences,
    discoveredCount,
    unknownCount,
    issues,
    detail: issues.length === 0 ? `Symlinks valid; ${declaredTestsInFences} mbt check tests discovered in moon test --outline` : issues.join("; "),
  };
}

function checkG7(repoDir, skipPg) {
  const t0 = Date.now();
  const issues = [];

  // 1. Ensure docs/axiom-roadmap/axiom-roadmap.md is untouched in working tree
  const roadmapDiff = runCmd("git", ["status", "--porcelain", "--", "docs/axiom-roadmap/axiom-roadmap.md"], repoDir);
  if (roadmapDiff.stdout.trim().length > 0) {
    issues.push("docs/axiom-roadmap/axiom-roadmap.md was modified (forbidden in task scope)");
  }

  // 2. Scan src/ for forbidden hardcoded 5432 / iris-wt- references (outside explicit negative validation tests)
  const mbtFiles = listFilesRecursive(path.join(repoDir, "src"), (f) => f.endsWith(".mbt") || f.endsWith(".c"));
  for (const f of mbtFiles) {
    const rel = path.relative(repoDir, f);
    if (rel === "src/driver/pg_driver_test.mbt" || rel === "src/driver/pg_common.mbt") continue;
    const content = fs.readFileSync(f, "utf8");
    if (/127\.0\.0\.1:5432|localhost:5432|iris-wt-/.test(content)) {
      issues.push(`Forbidden host PG 5432 or iris-wt- reference in ${rel}`);
    }
  }

  // 3. Ensure no orphan axiom_test_<wt_hash>_* databases remain in axiom-pg-test (127.0.0.1:55439)
  let orphanDbs = [];
  let pgUnreachable = false;
  if (!skipPg) {
    const realRepo = fs.realpathSync(repoDir);
    const hashRaw = fnv1a32Hex(repoDir);
    const hashReal = fnv1a32Hex(realRepo);
    const prefixes = Array.from(new Set([`axiom_test_${hashRaw}_`, `axiom_test_${hashReal}_`]));
    const psqlRes = runCmd(
      "psql",
      [
        ENV.AXIOM_PG_URL,
        "-Atc",
        "SELECT datname FROM pg_database WHERE datname LIKE 'axiom_test_%' ORDER BY datname;",
      ],
      repoDir
    );
    if (psqlRes.status !== 0) {
      pgUnreachable = true;
      issues.push(`psql check on 127.0.0.1:55439 unreachable: ${psqlRes.stderr}`);
    } else {
      const allDbs = psqlRes.stdout
        .split("\n")
        .map((s) => s.trim())
        .filter(Boolean);
      orphanDbs = allDbs.filter((d) => prefixes.some((p) => d.startsWith(p)));
      if (orphanDbs.length > 0) {
        issues.push(`Orphan PG test databases left for this worktree: ${orphanDbs.join(", ")}`);
      }
    }
  }

  return {
    id: "G7",
    name: "PG 55439 zero-orphan isolation & roadmap protection",
    status: pgUnreachable ? "UNKNOWN" : issues.length === 0 ? "PASS" : "FAIL",
    durationMs: Date.now() - t0,
    unknownCount: pgUnreachable ? 1 : 0,
    orphanDbs,
    issues,
    detail: issues.length === 0 ? "Zero orphan PG test databases for this worktree; no forbidden 5432/iris-wt-; roadmap untouched" : issues.join("; "),
  };
}

function main() {
  const args = process.argv.slice(2);
  let repoDir = process.cwd();
  let skipToolchain = false;
  let skipPg = false;
  let jsonOut = false;

  for (const a of args) {
    if (a === "--skip-toolchain") skipToolchain = true;
    else if (a === "--skip-pg") skipPg = true;
    else if (a === "--json") jsonOut = true;
    else if (!a.startsWith("-")) repoDir = path.resolve(a);
  }

  const results = [
    checkG1(repoDir, skipToolchain),
    checkG2(repoDir, skipToolchain),
    checkG3(repoDir),
    checkG4(repoDir),
    checkG5(repoDir),
    checkG6(repoDir, skipToolchain),
    checkG7(repoDir, skipPg),
  ];

  const passCount = results.filter((r) => r.status === "PASS").length;
  const failCount = results.filter((r) => r.status === "FAIL").length;
  const unknownCount = results.filter((r) => r.status === "UNKNOWN").length;
  const skippedCount = results.filter((r) => r.status === "SKIPPED").length;

  const summary = {
    repoDir,
    passCount,
    failCount,
    unknownCount,
    skippedCount,
    totalGates: results.length,
    results,
  };

  if (jsonOut) {
    console.log(JSON.stringify(summary, null, 2));
  } else {
    console.log(`=== Q-08 Gates Report (${repoDir}) ===`);
    for (const r of results) {
      console.log(`[${r.status}] ${r.id} (${r.name}) [${r.durationMs ?? 0}ms] — ${r.detail}`);
    }
    console.log(`Summary: pass=${passCount}, fail=${failCount}, unknown=${unknownCount}, skipped=${skippedCount}`);
  }

  process.exit(failCount > 0 || unknownCount > 0 ? 1 : 0);
}

main();
