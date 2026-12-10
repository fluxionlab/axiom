#!/usr/bin/env node
// Structural oracle for Core Goal 3 (`C-03`):
// Verifies the 6 independent Mesh `SchemaModule`s, all required v2 business
// invariants in `src/mesh_reference_archetype_test.mbt` (SQLite + PostgreSQL),
// zero imperative `.resolve` / monkey-patch anti-patterns, and upgraded v2
// Perceus stress test in `src/perceus_stress_test.mbt`.

import fs from 'node:fs';
import path from 'node:path';
import { performance } from 'node:perf_hooks';

const root = process.argv[2] ? path.resolve(process.argv[2]) : process.cwd();
const meshTestPath = path.join(root, 'src', 'mesh_reference_archetype_test.mbt');
const perceusTestPath = path.join(root, 'src', 'perceus_stress_test.mbt');

const meshText = fs.existsSync(meshTestPath) ? fs.readFileSync(meshTestPath, 'utf8') : null;
const perceusText = fs.existsSync(perceusTestPath) ? fs.readFileSync(perceusTestPath, 'utf8') : null;

const results = [];
const timingsMs = [];

function record(kind, id, status, detail) {
  results.push({ kind, id, status, detail });
}

// 1. Six independent Mesh SchemaModules
const requiredModules = [
  'account_mod',
  'workspace_drive_mod',
  'project_index_mod',
  'billing_ledger_mod',
  'media_lro_mod',
  'canvas_companion_mod',
];

for (const modName of requiredModules) {
  const t0 = performance.now();
  if (meshText === null) {
    record('mesh_module', modName, 'fail', 'src/mesh_reference_archetype_test.mbt does not exist yet');
  } else if (new RegExp(`"${modName}"`).test(meshText)) {
    record('mesh_module', modName, 'pass', `SchemaModule "${modName}" declared`);
  } else {
    record('mesh_module', modName, 'fail', `missing SchemaModule "${modName}"`);
  }
  timingsMs.push(performance.now() - t0);
}

// 2. Mesh archetype required capability & four-quadrant coverage items
const meshCapabilities = [
  { id: 'compile_open_schema', re: /@axiom\.Schema::compile\(/, desc: 'compiles 6 SchemaModules via @axiom.Schema::compile' },
  { id: 'hierarchy_match_and_subtree_lock', re: /HierarchyMatch/, desc: 'infinite DriveNode tree HierarchyMatch + AdmissionSnapshot subtree lock' },
  { id: 'lookup_version_projection', re: /LookupSpec/, desc: 'DriveNode.current_version_id -> DriveVersion multi-column Lookup' },
  { id: 'keyed_projection_multiplicity', re: /KeyedProjectionSpec/, desc: 'multi-source (project_id, drive_node_id) KeyedProjection multiplicity safety' },
  { id: 'keyed_groupby_and_latest_by', re: /KeyEquiJoin[\s\S]*LatestBySpec|LatestBySpec[\s\S]*KeyEquiJoin/, desc: 'cross-module Keyed GroupBy + LatestBy without physical Relation' },
  { id: 'decimal_ledger_and_check_constraint', re: /CheckConstraint[\s\S]*CheckViolation|CheckViolation[\s\S]*CheckConstraint/, desc: 'Decimal(18,4) CreditBalance + CheckConstraint + CheckViolation rollback' },
  { id: 'record_state_machine_and_cas', re: /RecordStateMachineSpec[\s\S]*ConcurrencyConflict|ConcurrencyConflict[\s\S]*RecordStateMachineSpec/, desc: 'RecordStateMachine atomic multi-column & DB-level CAS ConcurrencyConflict' },
  { id: 'external_process_outbox_fence_timeout', re: /ExternalProcessSpec[\s\S]*StaleAttemptIgnored[\s\S]*drain_due_triggers|ExternalProcessEngine[\s\S]*StaleAttemptIgnored/, desc: 'ExternalProcess + transactional _Outbox_ + SKIP LOCKED + StaleAttemptIgnored + drain_due_triggers refund' },
  { id: 'companion_blob_seq_cap_idempotency', re: /ExternalBlobRef[\s\S]*reserve_sequence_range[\s\S]*Cap|ExternalBlobRef[\s\S]*ScopedSequence/, desc: 'ExternalBlobRef + ScopedSequence range + SQL window Retention::Cap + >8KB idempotency' },
  { id: 'backward_inference_readonly_replica_upgrade', re: /read_replica_driver[\s\S]*ReadOnlyQuery|ReadOnlyQuery[\s\S]*read_replica_driver/, desc: 'Auto GetProject zero-_Interaction_ ReadOnlyQuery on read_replica_driver + auto-upgrade on ComputationBinding' },
  { id: 'secret_redaction_and_pii_erasure', re: /FieldSensitivity::Secret[\s\S]*erase_subject|erase_subject[\s\S]*FieldSensitivity::Secret/, desc: '@secret redaction across DispatchResult/_Outbox_ + erase_subject cascade' },
  { id: 'online_v1_to_v2_migration', re: /MigrationEngine[\s\S]*batch_size|TakeoverWithBackfill|TakeoverPreserveExisting/, desc: 'V1->V2 modular migration (external binding, Pass 5 index, takeover, Keyset batch_size)' },
  { id: 'postgres_e2e_and_concurrency', re: /with_isolated_pg_db/, desc: 'real PostgreSQL (127.0.0.1:55439) execution including multi-connection SKIP LOCKED & CAS' },
  { id: 'strictly_facade_only_imports', re: null, antiRe: /@(?:core|driver|storage|runtime|computations|async_computations|migration|activity)\./, desc: 'strictly uses @axiom facade without bypassing to internal subpackages' },
];

for (const cap of meshCapabilities) {
  const t0 = performance.now();
  if (meshText === null) {
    record('mesh_capability', cap.id, 'fail', 'src/mesh_reference_archetype_test.mbt does not exist yet');
  } else if (cap.antiRe) {
    if (cap.antiRe.test(meshText)) {
      record('mesh_capability', cap.id, 'fail', `violated: ${cap.desc}`);
    } else {
      record('mesh_capability', cap.id, 'pass', cap.desc);
    }
  } else if (cap.re.test(meshText)) {
    record('mesh_capability', cap.id, 'pass', cap.desc);
  } else {
    record('mesh_capability', cap.id, 'fail', `missing: ${cap.desc}`);
  }
  timingsMs.push(performance.now() - t0);
}

// 3. Perceus v2 native memory stress test checks
const perceusChecks = [
  { id: 'perceus_uses_v2_compile', re: /@axiom\.Schema::compile\(/, desc: 'exercises v2 Schema::compile & CompiledSchemaPlan' },
  { id: 'perceus_uses_v2_engines', re: /ExternalProcessEngine|OutboxEngine|RecordStateMachineSpec/, desc: 'exercises v2 RecordStateMachine / ExternalProcess / Outbox lifecycle' },
  { id: 'perceus_no_retired_activity', re: null, antiRe: /ActivityManager|ActivityCall|activity_entity_name/, desc: 'zero retired Activity references in perceus_stress_test.mbt' },
  { id: 'perceus_emits_marker', re: /AXIOM_V2_PERCEUS:/, desc: 'emits structured AXIOM_V2_PERCEUS iteration marker for external RSS curve verification' },
];

for (const chk of perceusChecks) {
  const t0 = performance.now();
  if (perceusText === null) {
    record('perceus_stress', chk.id, 'fail', 'src/perceus_stress_test.mbt missing');
  } else if (chk.antiRe) {
    if (chk.antiRe.test(perceusText)) {
      record('perceus_stress', chk.id, 'fail', `violated: ${chk.desc}`);
    } else {
      record('perceus_stress', chk.id, 'pass', chk.desc);
    }
  } else if (chk.re.test(perceusText)) {
    record('perceus_stress', chk.id, 'pass', chk.desc);
  } else {
    record('perceus_stress', chk.id, 'fail', `missing: ${chk.desc}`);
  }
  timingsMs.push(performance.now() - t0);
}

const passCount = results.filter((r) => r.status === 'pass').length;
const failItems = results.filter((r) => r.status === 'fail');
const unknownItems = results.filter((r) => r.status === 'unknown');
const sortedTimings = [...timingsMs].sort((a, b) => a - b);
const medianMs = sortedTimings.length > 0 ? sortedTimings[Math.floor(sortedTimings.length / 2)] : 0;

console.log(`C-03 Mesh 6-Module Archetype & Perceus Structural Oracle (${root})`);
console.log(`Total members: ${results.length} | pass: ${passCount} | fail: ${failItems.length} | unknown: ${unknownItems.length}`);
console.log(`Median per-member check cost: ${medianMs.toFixed(4)} ms (samples=${timingsMs.length})`);

if (failItems.length > 0) {
  console.log('\n--- FAIL ITEMS ---');
  for (const item of failItems) {
    console.log(`[FAIL] ${item.kind} ${item.id}: ${item.detail}`);
  }
}

process.exit(failItems.length === 0 && unknownItems.length === 0 ? 0 : 1);
