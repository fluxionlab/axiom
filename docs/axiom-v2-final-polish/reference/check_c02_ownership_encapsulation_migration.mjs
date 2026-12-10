#!/usr/bin/env node
// Executable structural & contract oracle for Core Goal 2 (C-02: REQ-05..REQ-06).
// Population: authoritative package interfaces (.mbti), all src/**/*.mbt for encapsulation scan,
// and core/computations/async_computations/migration/driver implementation & test files.

import fs from 'node:fs';
import path from 'node:path';

const args = process.argv.slice(2);
let root = process.cwd();
let jsonMode = false;
for (let i = 0; i < args.length; i++) {
  if (args[i] === '--root' && args[i + 1]) root = path.resolve(args[++i]);
  else if (args[i] === '--json') jsonMode = true;
}

function walkMbt(dir, out = []) {
  if (!fs.existsSync(dir)) return out;
  for (const ent of fs.readdirSync(dir, { withFileTypes: true })) {
    const p = path.join(dir, ent.name);
    if (ent.isDirectory()) walkMbt(p, out);
    else if (ent.name.endsWith('.mbt')) out.push(p);
  }
  return out;
}

function readFileSafe(relPath) {
  const full = path.join(root, relPath);
  if (!fs.existsSync(full)) return null;
  return fs.readFileSync(full, 'utf8');
}

function extractMbtiBlock(content, headerPrefix) {
  if (content === null) return null;
  const idx = content.indexOf(headerPrefix);
  if (idx < 0) return null;
  const end = content.indexOf('\n}', idx);
  if (end < 0) return null;
  return content.slice(idx, end + 2);
}

function extractFnBody(content, fnSignature) {
  if (content === null) return null;
  const idx = content.indexOf(fnSignature);
  if (idx < 0) return null;
  const nextSep = content.indexOf('\n///|', idx + fnSignature.length);
  return nextSep > 0 ? content.slice(idx, nextSep) : content.slice(idx);
}

const allMbtFiles = walkMbt(path.join(root, 'src')).sort();
const allTestFiles = allMbtFiles.filter((f) => f.endsWith('_test.mbt') || f.endsWith('_wbtest.mbt'));
const allTestSource = allTestFiles.length > 0
  ? allTestFiles.map((f) => fs.readFileSync(f, 'utf8')).join('\n')
  : null;

const coreMbti = readFileSafe('src/core/pkg.generated.mbti');
const runtimeMbti = readFileSafe('src/runtime/pkg.generated.mbti');
const compileMbt = readFileSafe('src/core/compile.mbt');
const schemaMbt = readFileSafe('src/core/schema.mbt');
const patchEvalMbt = readFileSafe('src/computations/patch_eval.mbt');
const asyncPatchEvalMbt = readFileSafe('src/async_computations/field_patch_eval.mbt');
const rsmMbt = readFileSafe('src/computations/record_state_machine.mbt');
const meshTestMbt = readFileSafe('src/mesh_reference_archetype_test.mbt');
const tabooTestMbt = readFileSafe('src/declaration_taboo_fuzz_test.mbt');
const recomputeExecMbt = readFileSafe('src/migration/recompute_executor.mbt');
const keysetBatchMbt = readFileSafe('src/migration/keyset_batch.mbt');
const depGraphMbt = readFileSafe('src/migration/dependency_graph.mbt');
const pgNativeMbt = readFileSafe('src/driver/pg_native.mbt');
const pgJsMbt = readFileSafe('src/driver/pg_js.mbt');

const results = [];
function addResult(id, req, status, detail) {
  results.push({ id, req, status, detail });
}

function evalAll(id, req, text, requiredAll, forbiddenAll = []) {
  if (text === null) {
    addResult(id, req, 'unknown', 'authoritative file or declaration block missing/unparseable');
    return;
  }
  const missing = requiredAll.filter((tok) => !text.includes(tok));
  const presentForbidden = forbiddenAll.filter((tok) => text.includes(tok));
  if (missing.length === 0 && presentForbidden.length === 0) {
    addResult(id, req, 'pass', 'all required structural invariants satisfied');
  } else {
    const parts = [];
    if (missing.length > 0) parts.push(`missing=[${missing.join('; ')}]`);
    if (presentForbidden.length > 0) parts.push(`forbidden_present=[${presentForbidden.join('; ')}]`);
    addResult(id, req, 'fail', parts.join(' '));
  }
}

// C02-01 (REQ-05.1): ScalarExpr / FieldPatchExpr support If & SubDecimal
{
  const scalarBlock = extractMbtiBlock(coreMbti, 'pub(all) enum ScalarExpr {');
  const patchBlock = extractMbtiBlock(coreMbti, 'pub(all) enum FieldPatchExpr {');
  if (scalarBlock === null || patchBlock === null) {
    addResult('C02-01', 'REQ-05', 'unknown', 'cannot parse ScalarExpr or FieldPatchExpr in core .mbti');
  } else {
    const combined = scalarBlock + '\n' + patchBlock;
    evalAll('C02-01', 'REQ-05', combined, [
      'If(',
      'SubDecimal(',
    ]);
  }
}

// C02-02 (REQ-05.1): Sync & async patch evaluators support If/SubDecimal AND have unified Div/Mod divide-by-zero semantics
{
  if (patchEvalMbt === null || asyncPatchEvalMbt === null) {
    addResult('C02-02', 'REQ-05', 'unknown', 'patch_eval.mbt or field_patch_eval.mbt missing');
  } else {
    const syncHas = patchEvalMbt.includes('SubDecimal') && patchEvalMbt.includes('If(');
    const asyncHas = asyncPatchEvalMbt.includes('SubDecimal') && asyncPatchEvalMbt.includes('If(');
    const syncDivNull =
      patchEvalMbt.includes('if b.is_zero() {\n        return @driver.SqlValue::Null') ||
      patchEvalMbt.includes('if b == 0.0 {\n        @driver.SqlValue::Null') ||
      patchEvalMbt.includes('if b == 0L {\n              @driver.SqlValue::Null');
    const asyncDivRaises = asyncPatchEvalMbt.includes('division by zero in ScalarExpr::Binary(Div)');
    const consistentDivZero = !syncDivNull && asyncDivRaises;
    if (syncHas && asyncHas && consistentDivZero) {
      addResult('C02-02', 'REQ-05', 'pass', 'sync & async patch evaluators support If/SubDecimal with unified div/mod zero semantics');
    } else {
      addResult(
        'C02-02',
        'REQ-05',
        'fail',
        `syncHas=${syncHas} asyncHas=${asyncHas} consistentDivZero=${consistentDivZero}`,
      );
    }
  }
}

// C02-03 (REQ-05.1): Regression tests for If, SubDecimal, and sync/async Div/Mod zero parity
evalAll('C02-03', 'REQ-05', allTestSource, [
  'SubDecimal',
  'patch_eval_div_mod_zero_parity',
]);

// C02-04 (REQ-05.2): RecordStateMachineSpec exposes unique natural-key lookup `target_lookup_key : String?`
{
  const rsmBlock = extractMbtiBlock(coreMbti, 'pub(all) struct RecordStateMachineSpec {');
  if (rsmBlock === null) {
    addResult('C02-04', 'REQ-05', 'unknown', 'cannot parse RecordStateMachineSpec in core .mbti');
  } else {
    evalAll('C02-04', 'REQ-05', rsmBlock, ['target_lookup_key : String?']);
  }
}

// C02-05 (REQ-05.2): RecordStateMachineHandle supports target_lookup_key AND Relation SQL WHERE CAS
{
  if (rsmMbt === null) {
    addResult('C02-05', 'REQ-05', 'unknown', 'src/computations/record_state_machine.mbt missing');
  } else {
    evalAll(
      'C02-05',
      'REQ-05',
      rsmMbt,
      ['target_lookup_key', 'compare_and_set_relation'],
      ['update_relation_by_id_in_tx'],
    );
  }
}

// C02-06 (REQ-05.2): Regression tests for natural-key RecordStateMachine targeting & Relation SQL WHERE CAS
evalAll('C02-06', 'REQ-05', allTestSource, [
  'target_lookup_key',
  'relation_rsm_sql_where_cas',
]);

// C02-07 (REQ-05.3): Theorem 1 & DerivedFieldGuard cover ExternalProcess non-state patches & ScheduledTrigger.on_due_patches
{
  const thm1 = extractFnBody(compileMbt, 'fn enforce_theorem_1_unique_owners(');
  const derivedFn = extractFnBody(schemaMbt, 'pub fn Schema::derived_fields(');
  if (thm1 === null || derivedFn === null) {
    addResult('C02-07', 'REQ-05', 'unknown', 'cannot parse enforce_theorem_1_unique_owners or Schema::derived_fields');
  } else {
    const okThm1 = thm1.includes('scheduled_triggers') && thm1.includes('on_due_patches') && thm1.includes('on_completed');
    const okDerived = derivedFn.includes('scheduled_triggers') && derivedFn.includes('on_due_patches') && derivedFn.includes('on_completed');
    if (okThm1 && okDerived) {
      addResult('C02-07', 'REQ-05', 'pass', 'Theorem 1 and Schema::derived_fields both cover ExternalProcess non-state patches and ScheduledTrigger on_due_patches');
    } else {
      addResult('C02-07', 'REQ-05', 'fail', `okThm1=${okThm1} okDerived=${okDerived}`);
    }
  }
}

// C02-08 (REQ-05.3): validate_external_process_state_coownership removes `_ => ()` and validates If leaves recursively
{
  const coown = extractFnBody(compileMbt, 'fn validate_external_process_state_coownership(');
  if (coown === null) {
    addResult('C02-08', 'REQ-05', 'unknown', 'cannot parse validate_external_process_state_coownership');
  } else {
    evalAll(
      'C02-08',
      'REQ-05',
      coown,
      ['If('],
      ['_ => ()'],
    );
  }
}

// C02-09 (REQ-05.3): Declaration taboo fuzz covers ExternalProcess non-state patch conflict, ScheduledTrigger on_due_patches conflict, and dynamic co-owned state_property rejection
evalAll('C02-09', 'REQ-05', tabooTestMbt, [
  'external_process_non_state_patch_duplicate_owner',
  'scheduled_trigger_on_due_patch_duplicate_owner',
  'external_process_coowned_state_dynamic_outcome_path',
]);

// C02-10 (REQ-05.4): ComputationContext hides storage & tx fields and exposes zero raw write bypasses
{
  const ctxBlock = extractMbtiBlock(runtimeMbti, 'pub struct ComputationContext {');
  if (runtimeMbti === null || ctxBlock === null) {
    addResult('C02-10', 'REQ-05', 'unknown', 'cannot parse ComputationContext in runtime .mbti');
  } else {
    const noRawFields =
      !ctxBlock.includes('storage : @storage.ERStorage') &&
      !ctxBlock.includes('tx : &@driver.TransactionConn');
    const noRawWrites =
      !runtimeMbti.includes('ComputationContext::update_in_tx') &&
      !runtimeMbti.includes('ComputationContext::create_in_tx') &&
      !runtimeMbti.includes('ComputationContext::delete_in_tx');
    if (noRawFields && noRawWrites) {
      addResult('C02-10', 'REQ-05', 'pass', 'ComputationContext hides storage/tx and exposes no raw bypass write methods');
    } else {
      addResult('C02-10', 'REQ-05', 'fail', `noRawFields=${noRawFields} noRawWrites=${noRawWrites}`);
    }
  }
}

// C02-11 (REQ-05.4): Whole-repo scan outside src/runtime/ finds 0 raw ctx.storage/ctx.tx accesses
{
  if (allMbtFiles.length === 0) {
    addResult('C02-11', 'REQ-05', 'unknown', 'no .mbt files found under src/');
  } else {
    const bypassRe = /\b(?:ctx|comp_ctx)\.(?:storage|tx)\./g;
    const hits = [];
    for (const full of allMbtFiles) {
      const rel = path.relative(root, full).replace(/\\/g, '/');
      if (rel.startsWith('src/runtime/')) continue;
      const lines = fs.readFileSync(full, 'utf8').split('\n');
      for (let i = 0; i < lines.length; i++) {
        const line = lines[i];
        const codePart = line.includes('//') ? line.slice(0, line.indexOf('//')) : line;
        if (bypassRe.test(codePart)) {
          hits.push(`${rel}:${i + 1}`);
        }
        bypassRe.lastIndex = 0;
      }
    }
    if (hits.length === 0) {
      addResult('C02-11', 'REQ-05', 'pass', 'zero raw ctx.storage/ctx.tx accesses outside src/runtime/');
    } else {
      addResult('C02-11', 'REQ-05', 'fail', `found ${hits.length} raw ctx.storage/ctx.tx accesses outside src/runtime/ (e.g. ${hits.slice(0, 5).join(', ')})`);
    }
  }
}

// C02-12 (REQ-05.4): Mesh CreditBalance settlement/refund is 100% declarative (zero bypass write)
{
  if (meshTestMbt === null) {
    addResult('C02-12', 'REQ-05', 'unknown', 'src/mesh_reference_archetype_test.mbt missing');
  } else {
    evalAll(
      'C02-12',
      'REQ-05',
      meshTestMbt,
      ['target_lookup_key=Some("workspace_id")', 'SubDecimal'],
      ['ctx.storage.update_in_tx'],
    );
  }
}

// C02-13 (REQ-06): Migration StateGraphMapping & persisted-state legality gating handle RecordStateMachine in BOTH single-tx and keyset paths
{
  if (recomputeExecMbt === null || keysetBatchMbt === null) {
    addResult('C02-13', 'REQ-06', 'unknown', 'recompute_executor.mbt or keyset_batch.mbt missing');
  } else {
    const rIdx = recomputeExecMbt.indexOf('state_graph_mapping_by_ctx.get(item.data_context)');
    const kIdx = keysetBatchMbt.indexOf('state_graph_mapping_by_ctx.get(item.data_context)');
    if (rIdx < 0 || kIdx < 0) {
      addResult('C02-13', 'REQ-06', 'unknown', 'cannot locate state_graph_mapping_by_ctx block in recompute_executor.mbt or keyset_batch.mbt');
    } else {
      const rWindow = recomputeExecMbt.slice(Math.max(0, rIdx - 300), rIdx + 1600);
      const kWindow = keysetBatchMbt.slice(Math.max(0, kIdx - 300), kIdx + 1600);
      const okRecompute = rWindow.includes('RecordStateMachine(');
      const okKeyset = kWindow.includes('RecordStateMachine(');
      if (okRecompute && okKeyset) {
        addResult('C02-13', 'REQ-06', 'pass', 'both single-tx and keyset StateGraphMapping blocks handle RecordStateMachine');
      } else {
        addResult('C02-13', 'REQ-06', 'fail', `okRecompute=${okRecompute} okKeyset=${okKeyset}`);
      }
    }
  }
}

// C02-14 (REQ-06): decode_bool_exp_json & extract_bool_exp_atom_keys handle HierarchyMatch
{
  const decodeFn = extractFnBody(recomputeExecMbt, 'fn decode_bool_exp_json(');
  const extractAtomsFn = extractFnBody(depGraphMbt, 'fn extract_bool_exp_atom_keys(');
  if (decodeFn === null || extractAtomsFn === null) {
    addResult('C02-14', 'REQ-06', 'unknown', 'cannot parse decode_bool_exp_json or extract_bool_exp_atom_keys');
  } else {
    const okDecode = decodeFn.includes('"HierarchyMatch"');
    const okAtoms = extractAtomsFn.includes('HierarchyMatch');
    if (okDecode && okAtoms) {
      addResult('C02-14', 'REQ-06', 'pass', 'HierarchyMatch supported in decode_bool_exp_json and extract_bool_exp_atom_keys');
    } else {
      addResult('C02-14', 'REQ-06', 'fail', `okDecode=${okDecode} okAtoms=${okAtoms}`);
    }
  }
}

// C02-15 (REQ-06): Both native & js PostgresDriver advisory locks use dedicated out-of-pool physical connection (no pool starvation)
{
  const natAdv = extractFnBody(pgNativeMbt, 'pub impl DatabaseDriver for PostgresDriver with fn try_acquire_advisory_lock(');
  const jsAdv = extractFnBody(pgJsMbt, 'pub impl DatabaseDriver for PostgresDriver with fn try_acquire_advisory_lock(');
  if (natAdv === null || jsAdv === null) {
    addResult('C02-15', 'REQ-06', 'unknown', 'cannot parse try_acquire_advisory_lock in pg_native.mbt or pg_js.mbt');
  } else {
    const natFixed = !natAdv.includes('self.acquire_conn()');
    const jsFixed = !jsAdv.includes('self.acquire_conn()');
    if (natFixed && jsFixed) {
      addResult('C02-15', 'REQ-06', 'pass', 'both native and js PostgresDriver advisory locks avoid pool slot starvation');
    } else {
      addResult('C02-15', 'REQ-06', 'fail', `natFixed=${natFixed} jsFixed=${jsFixed}`);
    }
  }
}

// C02-16 (REQ-06): Regression tests for RSM StateGraphMapping, HierarchyMatch manifest round-trip, and PG max_connections=1 migration lock
evalAll('C02-16', 'REQ-06', allTestSource, [
  'rsm_state_graph_mapping_migration',
  'hierarchy_match_manifest_roundtrip',
  'pg_max_connections_1_migration_advisory_lock',
]);

const pass = results.filter((r) => r.status === 'pass').length;
const fail = results.filter((r) => r.status === 'fail').length;
const unknown = results.filter((r) => r.status === 'unknown').length;

if (jsonMode) {
  console.log(JSON.stringify({ contract: 'C-02', total: results.length, pass, fail, unknown, results }, null, 2));
} else {
  console.log(`C-02 (REQ-05..REQ-06) | total=${results.length} pass=${pass} fail=${fail} unknown=${unknown}`);
  for (const r of results) {
    console.log(`  [${r.status.toUpperCase()}] ${r.id} (${r.req}): ${r.detail}`);
  }
}
process.exit(fail === 0 && unknown === 0 ? 0 : 1);
