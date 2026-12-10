#!/usr/bin/env node
// Executable structural & contract oracle for Core Goal 1 (C-01: REQ-01..REQ-04).
// Population: authoritative package interfaces & source/test files across src/.
// Uses strict requiredAll conjunctions (zero loose disjunctions) and an explicit
// `unknown` branch whenever an authoritative file or .mbti declaration cannot be parsed.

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

const allTestFiles = walkMbt(path.join(root, 'src'))
  .filter((f) => f.endsWith('_test.mbt') || f.endsWith('_wbtest.mbt'))
  .sort();
const allTestSource = allTestFiles.length > 0
  ? allTestFiles.map((f) => fs.readFileSync(f, 'utf8')).join('\n')
  : null;

const coreMbti = readFileSafe('src/core/pkg.generated.mbti');
const compilerPasses = readFileSafe('src/core/compiler_passes.mbt');
const corePlanMbt = readFileSafe('src/core/plan.mbt');
const transformMbt = readFileSafe('src/computations/transform.mbt');
const customMbt = readFileSafe('src/computations/custom.mbt');
const realTimeMbt = readFileSafe('src/computations/real_time.mbt');
const boolAggMbt = readFileSafe('src/computations/bool_agg.mbt');
const aggCommonMbt = readFileSafe('src/computations/agg_common.mbt');
const setBackfillMbt = readFileSafe('src/migration/set_backfill.mbt');
const recomputeExecMbt = readFileSafe('src/migration/recompute_executor.mbt');
const admissionMbt = readFileSafe('src/runtime/admission_snapshot.mbt');
const manifestMbt = readFileSafe('src/migration/manifest.mbt');
const meshTestMbt = readFileSafe('src/mesh_reference_archetype_test.mbt');
const ivmFuzzMbt = readFileSafe('src/computations/v2_relational_ivm_generative_fuzz_test.mbt');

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

// C01-01 (REQ-01): EventDepSpec struct exposes interaction_names AND EventDepSpec::for_interactions
{
  const eventDepBlock = extractMbtiBlock(coreMbti, 'pub(all) struct EventDepSpec {');
  if (coreMbti === null || eventDepBlock === null) {
    addResult('C01-01', 'REQ-01', 'unknown', 'cannot parse EventDepSpec in src/core/pkg.generated.mbti');
  } else {
    const hasField = eventDepBlock.includes('interaction_names : Array[String]');
    const hasCtor = coreMbti.includes('pub fn EventDepSpec::for_interactions(');
    if (hasField && hasCtor) {
      addResult('C01-01', 'REQ-01', 'pass', 'EventDepSpec.interaction_names and EventDepSpec::for_interactions present');
    } else {
      addResult('C01-01', 'REQ-01', 'fail', `hasField=${hasField} hasCtor=${hasCtor}`);
    }
  }
}

// C01-02 (REQ-01): Pass 2 EventTrack & Custom.event_deps honor interaction_names + CompiledSchemaPlan explain() wildcard diagnostic
{
  if (compilerPasses === null || corePlanMbt === null) {
    addResult('C01-02', 'REQ-01', 'unknown', 'src/core/compiler_passes.mbt or src/core/plan.mbt missing');
  } else {
    const eventTrackIdx = compilerPasses.indexOf('EventTrack(event_deps~)');
    const customDepsIdx = compilerPasses.indexOf('for ed in cc.event_deps');
    const explainBody = extractFnBody(corePlanMbt, 'pub fn CompiledSchemaPlan::explain(');
    if (eventTrackIdx < 0 || customDepsIdx < 0 || explainBody === null) {
      addResult('C01-02', 'REQ-01', 'unknown', 'cannot parse EventTrack, Custom.event_deps, or CompiledSchemaPlan::explain');
    } else {
      const eventTrackChunk = compilerPasses.slice(eventTrackIdx, eventTrackIdx + 800);
      const customChunk = compilerPasses.slice(customDepsIdx, customDepsIdx + 800);
      const okTrack = eventTrackChunk.includes('interaction_names');
      const okCustom = customChunk.includes('interaction_names');
      const okExplain = explainBody.includes('wildcard_interaction_listeners');
      if (okTrack && okCustom && okExplain) {
        addResult('C01-02', 'REQ-01', 'pass', 'Pass 2 exact interaction_names routing and CompiledSchemaPlan::explain wildcard diagnostic present');
      } else {
        addResult('C01-02', 'REQ-01', 'fail', `okTrack=${okTrack} okCustom=${okCustom} okExplain=${okExplain}`);
      }
    }
  }
}

// C01-03 (REQ-01): TransformHandle & CustomHandle expose event_interaction_names exact routing
{
  if (transformMbt === null || customMbt === null) {
    addResult('C01-03', 'REQ-01', 'unknown', 'transform.mbt or custom.mbt missing');
  } else {
    const okTransform =
      transformMbt.includes('event_interaction_names') &&
      transformMbt.includes('interaction_names');
    const okCustom =
      customMbt.includes('event_interaction_names') &&
      customMbt.includes('interaction_names');
    if (okTransform && okCustom) {
      addResult('C01-03', 'REQ-01', 'pass', 'TransformHandle and CustomHandle expose exact event_interaction_names routing');
    } else {
      addResult('C01-03', 'REQ-01', 'fail', `okTransform=${okTransform} okCustom=${okCustom}`);
    }
  }
}

// C01-04 (REQ-01): Regression & SQL-count test proving non-targeted Auto Get keeps ReadOnlyQuery zero-write
evalAll('C01-04', 'REQ-01', allTestSource, [
  'EventDepSpec::for_interactions',
  'event_dep_exact_interaction_preserves_auto_get_readonly',
]);

// C01-05 (REQ-02): RealTimeHandle::resolve_target_ids reads targeted host_entity & record_id for O(1) direct lookup
{
  const rtResolve = extractFnBody(realTimeMbt, 'fn resolve_target_ids(');
  if (rtResolve === null) {
    addResult('C01-05', 'REQ-02', 'unknown', 'cannot parse RealTimeHandle::resolve_target_ids');
  } else {
    evalAll('C01-05', 'REQ-02', rtResolve, [
      'host_entity',
      'record_id',
      'find_all_host_ids',
    ]);
  }
}

// C01-06 (REQ-02): Broadcast vs targeted _ClockTick_ wakeup parity test present
evalAll('C01-06', 'REQ-02', allTestSource, [
  'realtime_broadcast_recompute_scans_due_hosts',
]);

// C01-07 (REQ-02): >= 500-row RealTime single-row targeted wakeup SQL query count probe present
evalAll('C01-07', 'REQ-02', allTestSource, [
  'realtime_targeted_wakeup_no_full_scan',
]);

// C01-08 (REQ-03): Every & Any O(1) persisted (total_count, matched_count) dual-counter maintenance
{
  if (boolAggMbt === null || aggCommonMbt === null) {
    addResult('C01-08', 'REQ-03', 'unknown', 'bool_agg.mbt or agg_common.mbt missing');
  } else {
    const combined = boolAggMbt + '\n' + aggCommonMbt;
    evalAll(
      'C01-08',
      'REQ-03',
      combined,
      [
        '__axiom_bool__:',
        'lock_entity_host_for_update_if_pg',
        'total_count',
        'matched_count',
      ],
      [
        'NeedsFullRecompute',
        'Every: equi-join rebind removed false member or may empty not_empty host',
        'Any: equi-join rebind removed true member from host',
      ],
    );
  }
}

// C01-09 (REQ-03): Migration clear_computation_internal_cache_in_tx AND set_backfill both clear/align persisted __axiom_bool__: counters
{
  const clearCacheFn = extractFnBody(recomputeExecMbt, 'async fn clear_computation_internal_cache_in_tx(');
  if (setBackfillMbt === null || clearCacheFn === null) {
    addResult('C01-09', 'REQ-03', 'unknown', 'src/migration/set_backfill.mbt or clear_computation_internal_cache_in_tx missing');
  } else {
    const okClearCache = clearCacheFn.includes('__axiom_bool__:');
    const okSetBackfill = setBackfillMbt.includes('__axiom_bool__:');
    if (okClearCache && okSetBackfill) {
      addResult('C01-09', 'REQ-03', 'pass', 'both clear_computation_internal_cache_in_tx and set_backfill.mbt handle __axiom_bool__:');
    } else {
      addResult('C01-09', 'REQ-03', 'fail', `okClearCache=${okClearCache} okSetBackfill=${okSetBackfill}`);
    }
  }
}

// C01-10 (REQ-03): SQL query count probe proving Every/Any witness-loss & cross-group moves do 0 source-table find_records scans
evalAll('C01-10', 'REQ-03', allTestSource, [
  'bool_agg_witness_loss_zero_source_scan',
]);

// C01-11 (REQ-03): IVM generative fuzz verifies Every/Any witness-loss incremental zero-full-recompute invariant
{
  if (ivmFuzzMbt === null) {
    addResult('C01-11', 'REQ-03', 'unknown', 'src/computations/v2_relational_ivm_generative_fuzz_test.mbt missing');
  } else {
    evalAll('C01-11', 'REQ-03', ivmFuzzMbt, [
      'Every',
      'Any',
      'AXIOM_FUZZ_SEEDS',
      'bool_agg_incremental_witness_loss',
    ]);
  }
}

// C01-12 (REQ-04): AdmissionLockMode::HierarchyLock in core .mbti, Pass 5 index inference, and migration manifest
{
  const admBlock = extractMbtiBlock(coreMbti, 'pub(all) enum AdmissionLockMode {');
  if (coreMbti === null || admBlock === null || manifestMbt === null || compilerPasses === null) {
    addResult('C01-12', 'REQ-04', 'unknown', 'cannot parse AdmissionLockMode or manifest/compiler_passes');
  } else {
    const okMbti =
      admBlock.includes('HierarchyLock(') &&
      admBlock.includes('root_id_path~ : String') &&
      admBlock.includes('parent_key~ : String');
    const okPass5 = compilerPasses.includes('AdmissionLockMode::HierarchyLock');
    const okManifest = manifestMbt.includes('AdmissionLockMode::HierarchyLock');
    if (okMbti && okPass5 && okManifest) {
      addResult('C01-12', 'REQ-04', 'pass', 'HierarchyLock declared in core, indexed in Pass 5, and encoded in migration manifest');
    } else {
      addResult('C01-12', 'REQ-04', 'fail', `okMbti=${okMbti} okPass5=${okPass5} okManifest=${okManifest}`);
    }
  }
}

// C01-13 (REQ-04): Runtime acquire_admission_snapshot dynamically resolves root_id_path via recursive FOR UPDATE
{
  const acqBody = extractFnBody(admissionMbt, 'async fn acquire_admission_snapshot(');
  if (acqBody === null) {
    addResult('C01-13', 'REQ-04', 'unknown', 'cannot parse acquire_admission_snapshot in admission_snapshot.mbt');
  } else {
    evalAll('C01-13', 'REQ-04', acqBody, [
      'AdmissionLockMode::HierarchyLock',
      'extract_context_path_string',
      'MatchExp::HierarchyMatch',
    ]);
  }
}

// C01-14 (REQ-04): Mesh prototype removes hardcoded subtree_lock_root_id and uses dynamic HierarchyLock
{
  if (meshTestMbt === null) {
    addResult('C01-14', 'REQ-04', 'unknown', 'src/mesh_reference_archetype_test.mbt missing');
  } else {
    evalAll(
      'C01-14',
      'REQ-04',
      meshTestMbt,
      ['AdmissionLockMode::HierarchyLock'],
      ['subtree_lock_root_id', 'node_root_a'],
    );
  }
}

// C01-15 (REQ-04): Dual-connection PostgreSQL concurrency test for dynamic HierarchyLock
evalAll('C01-15', 'REQ-04', allTestSource, [
  'AdmissionLockMode::HierarchyLock',
  'dynamic_hierarchy_lock_pg_concurrency',
]);

const pass = results.filter((r) => r.status === 'pass').length;
const fail = results.filter((r) => r.status === 'fail').length;
const unknown = results.filter((r) => r.status === 'unknown').length;

if (jsonMode) {
  console.log(JSON.stringify({ contract: 'C-01', total: results.length, pass, fail, unknown, results }, null, 2));
} else {
  console.log(`C-01 (REQ-01..REQ-04) | total=${results.length} pass=${pass} fail=${fail} unknown=${unknown}`);
  for (const r of results) {
    console.log(`  [${r.status.toUpperCase()}] ${r.id} (${r.req}): ${r.detail}`);
  }
}
process.exit(fail === 0 && unknown === 0 ? 0 : 1);
