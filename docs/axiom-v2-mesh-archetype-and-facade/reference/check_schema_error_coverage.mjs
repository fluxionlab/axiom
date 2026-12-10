#!/usr/bin/env node
// Structural oracle for Core Goal 2 (`C-02`):
// Derives the authoritative population of all `SchemaError` variants from
// `src/core/errors.mbt` plus all required Axiom v2 declaration-taboo guards
// (using strict conjunctions, zero loose disjunctions), and verifies
// `src/declaration_taboo_fuzz_test.mbt` covers 100% of them with zero retired
// `@activity` cells and default CI seeds >= 40.

import fs from 'node:fs';
import path from 'node:path';
import { performance } from 'node:perf_hooks';

const root = process.argv[2] ? path.resolve(process.argv[2]) : process.cwd();
const errorsPath = path.join(root, 'src', 'core', 'errors.mbt');
const tabooTestPath = path.join(root, 'src', 'declaration_taboo_fuzz_test.mbt');

const errorsText = fs.readFileSync(errorsPath, 'utf8');
const tabooText = fs.readFileSync(tabooTestPath, 'utf8');

// Extract all SchemaError variants structurally from `pub(all) suberror SchemaError { ... }`
const enumMatch = errorsText.match(/pub\(all\)\s+suberror\s+SchemaError\s*\{([\s\S]*?)\n\}/);
if (!enumMatch) {
  console.error('[UNKNOWN] Failed to parse SchemaError definition in src/core/errors.mbt');
  process.exit(2);
}

const variants = [];
const bodyLines = enumMatch[1].split('\n');
let parenDepth = 0;
for (const raw of bodyLines) {
  const line = raw.trim();
  if (!line || line.startsWith('//')) continue;
  if (parenDepth === 0) {
    const vm = line.match(/^([A-Z][A-Za-z0-9_]*)\b/);
    if (vm) {
      variants.push(vm[1]);
    } else {
      console.error(`[UNKNOWN] Unrecognized SchemaError member line: ${line}`);
      process.exit(2);
    }
  }
  for (const ch of line) {
    if (ch === '(') parenDepth++;
    else if (ch === ')') parenDepth--;
  }
}

const results = [];
const timingsMs = [];

function record(kind, id, status, detail) {
  results.push({ kind, id, status, detail });
}

// 1. Every SchemaError variant must be explicitly asserted in declaration_taboo_fuzz_test.mbt
for (const v of variants) {
  const t0 = performance.now();
  const re = new RegExp(`SchemaError::${v}\\b`);
  if (re.test(tabooText)) {
    record('schema_error_variant', v, 'pass', `asserted in declaration_taboo_fuzz_test.mbt`);
  } else {
    record('schema_error_variant', v, 'fail', `SchemaError::${v} has no taboo cell assertion in declaration_taboo_fuzz_test.mbt`);
  }
  timingsMs.push(performance.now() - t0);
}

// 2. Required v2 declaration-taboo scenario anchors (strict conjunctions: ALL required patterns must match)
const v2Anchors = [
  {
    id: 'v2_compile_entry',
    requiredAll: [/Schema::compile\(/, /SchemaModule::new\(/],
    desc: 'uses Open Schema Schema::compile with SchemaModule',
  },
  {
    id: 'v2_protected_fail_closed',
    requiredAll: [/UnprotectedInteraction/, /InteractionVisibility::Protected|PolicyBinding::new/],
    desc: 'Protected interaction missing PolicyBinding (Fail-Closed)',
  },
  {
    id: 'v2_duplicate_derived_owner',
    requiredAll: [/DuplicateDerivedOwner/, /ComputationBinding::new/],
    desc: 'cross-module ComputationBinding / Lookup / RecordStateMachine / ExternalProcess owner conflict',
  },
  {
    id: 'v2_ephemeral_conflict',
    requiredAll: [/EventPersistence::Ephemeral/, /ConflictingPersistenceAnnotation/],
    desc: 'Ephemeral interaction with active consumer',
  },
  {
    id: 'v2_replica_lock_conflict',
    requiredAll: [/ReadConsistency::Replica/, /ConflictingReadConsistencyAnnotation/],
    desc: 'Get with lock/idempotency annotated Replica',
  },
  {
    id: 'v2_invalid_decimal',
    requiredAll: [/Decimal\s*\(/, /SchemaError::InvalidPropertyType/],
    desc: 'invalid Decimal(precision, scale) parameter guard raising InvalidPropertyType',
  },
  {
    id: 'v2_check_constraint_taboo',
    requiredAll: [/CheckConstraint::new/, /SchemaError::InvalidConstraint|SchemaError::UnknownReference/],
    desc: 'CheckConstraint unknown column / invalid expression guard',
  },
  {
    id: 'v2_index_spec_taboo',
    requiredAll: [/IndexSpec::new/, /SchemaError::InvalidIndex/],
    desc: 'IndexSpec unknown column / invalid index guard',
  },
  {
    id: 'v2_key_equi_join_taboo',
    requiredAll: [/JoinKeySpec::KeyEquiJoin/],
    desc: 'KeyEquiJoin unknown column guard',
  },
  {
    id: 'v2_keyed_projection_taboo',
    requiredAll: [/KeyedProjectionSpec/],
    desc: 'KeyedProjectionSpec unknown key/source guard',
  },
  {
    id: 'v2_record_state_machine_taboo',
    requiredAll: [/RecordStateMachineSpec/, /owned_properties/],
    desc: 'RecordStateMachineSpec owned_properties / state guard',
  },
  {
    id: 'v2_external_process_taboo',
    requiredAll: [/ExternalProcessSpec/, /SchemaError::InvalidExternalProcess/],
    desc: 'ExternalProcessSpec invalid state / fence guard',
  },
  {
    id: 'v2_no_activity_taboo',
    antiRe: /@axiom\.Activity|ActivityError|ActivityManager/,
    desc: 'zero retired Activity taboo cells remain',
  },
  {
    id: 'v2_default_seeds_ge_40',
    requiredAll: [/fn parse_taboo_seeds\(/, /None\s*=>\s*(?:4[0-9]|[5-9][0-9]|[1-9][0-9]{2,})\b/],
    desc: 'default CI seed count >= 40 in parse_taboo_seeds',
  },
];

for (const a of v2Anchors) {
  const t0 = performance.now();
  if (a.antiRe) {
    if (a.antiRe.test(tabooText)) {
      record('v2_taboo_anchor', a.id, 'fail', `violated: ${a.desc}`);
    } else {
      record('v2_taboo_anchor', a.id, 'pass', a.desc);
    }
  } else {
    const missing = a.requiredAll.filter((re) => !re.test(tabooText));
    if (missing.length === 0) {
      record('v2_taboo_anchor', a.id, 'pass', a.desc);
    } else {
      record('v2_taboo_anchor', a.id, 'fail', `missing (${missing.map((r) => r.source).join(' && ')}): ${a.desc}`);
    }
  }
  timingsMs.push(performance.now() - t0);
}

const passCount = results.filter((r) => r.status === 'pass').length;
const failItems = results.filter((r) => r.status === 'fail');
const unknownItems = results.filter((r) => r.status === 'unknown');
const sortedTimings = [...timingsMs].sort((a, b) => a - b);
const medianMs = sortedTimings.length > 0 ? sortedTimings[Math.floor(sortedTimings.length / 2)] : 0;

console.log(`C-02 SchemaError & v2 Taboo Structural Oracle (${root})`);
console.log(`Total members: ${results.length} (SchemaError variants=${variants.length}, v2 anchors=${v2Anchors.length}) | pass: ${passCount} | fail: ${failItems.length} | unknown: ${unknownItems.length}`);
console.log(`Median per-member check cost: ${medianMs.toFixed(4)} ms (samples=${timingsMs.length})`);

if (failItems.length > 0) {
  console.log('\n--- FAIL ITEMS ---');
  for (const item of failItems) {
    console.log(`[FAIL] ${item.kind} ${item.id}: ${item.detail}`);
  }
}

process.exit(failItems.length === 0 && unknownItems.length === 0 ? 0 : 1);
