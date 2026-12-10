#!/usr/bin/env node
// Executable structural & whole-repo hygiene oracle for Core Goal 3 (C-03: REQ-07).
// Population: ALL src/**/*.mbt files, ALL src/**/pkg.generated.mbti, README.mbt.md,
// src/perceus_stress_test.mbt, and core/runtime/async_computations/storage/facade sources.

import fs from 'node:fs';
import path from 'node:path';

const args = process.argv.slice(2);
let root = process.cwd();
let jsonMode = false;
for (let i = 0; i < args.length; i++) {
  if (args[i] === '--root' && args[i + 1]) root = path.resolve(args[++i]);
  else if (args[i] === '--json') jsonMode = true;
}

function walkByExt(dir, exts, out = []) {
  if (!fs.existsSync(dir)) return out;
  for (const ent of fs.readdirSync(dir, { withFileTypes: true })) {
    const p = path.join(dir, ent.name);
    if (ent.isDirectory()) walkByExt(p, exts, out);
    else if (exts.some((ext) => ent.name.endsWith(ext))) out.push(p);
  }
  return out;
}

function readFileSafe(relPath) {
  const full = path.join(root, relPath);
  if (!fs.existsSync(full)) return null;
  return fs.readFileSync(full, 'utf8');
}

function extractFnBody(content, fnSignature) {
  if (content === null) return null;
  const idx = content.indexOf(fnSignature);
  if (idx < 0) return null;
  const nextSep = content.indexOf('\n///|', idx + fnSignature.length);
  return nextSep > 0 ? content.slice(idx, nextSep) : content.slice(idx);
}

const allMbtFiles = walkByExt(path.join(root, 'src'), ['.mbt']).sort();
const allMbtiFiles = walkByExt(path.join(root, 'src'), ['.mbti']).sort();
const allTestFiles = allMbtFiles.filter((f) => f.endsWith('_test.mbt') || f.endsWith('_wbtest.mbt'));
const allTestSource = allTestFiles.length > 0
  ? allTestFiles.map((f) => fs.readFileSync(f, 'utf8')).join('\n')
  : null;

const compilerPasses = readFileSafe('src/core/compiler_passes.mbt');
const controllerMbt = readFileSafe('src/runtime/controller.mbt');
const epMbt = readFileSafe('src/async_computations/external_process.mbt');
const trigMbt = readFileSafe('src/async_computations/scheduled_trigger.mbt');
const storageMbti = readFileSafe('src/storage/pkg.generated.mbti');
const storageTypesMbt = readFileSafe('src/storage/types.mbt');
const coreMbti = readFileSafe('src/core/pkg.generated.mbti');
const rootMbti = readFileSafe('src/pkg.generated.mbti');
const facadeMbt = readFileSafe('src/facade.mbt');
const readmeMbt = readFileSafe('README.mbt.md');
const perceusMbt = readFileSafe('src/perceus_stress_test.mbt');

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

// C03-01: Pass 5 extract_indexes_from_conditions stops synthesizing table indexes from pure payload Condition.predicate + DecimalValue in eval_payload_bool_exp
{
  const idxFn = extractFnBody(compilerPasses, 'fn extract_indexes_from_conditions(');
  const evalFn = extractFnBody(controllerMbt, 'fn eval_payload_bool_exp(');
  if (idxFn === null || evalFn === null) {
    addResult('C03-01', 'REQ-07.1', 'unknown', 'cannot parse extract_indexes_from_conditions or eval_payload_bool_exp');
  } else {
    const noPayloadIdx = !idxFn.includes('c.predicate');
    // Check DecimalValue support in eval_payload_bool_exp or its direct comparison helper in controller.mbt
    const hasDecimalPayloadCmp =
      evalFn.includes('Decimal') ||
      controllerMbt.includes('eval_payload_decimal_compare');
    if (noPayloadIdx && hasDecimalPayloadCmp) {
      addResult('C03-01', 'REQ-07.1', 'pass', 'Condition.predicate excluded from table index synthesis and DecimalValue payload compare supported');
    } else {
      addResult('C03-01', 'REQ-07.1', 'fail', `noPayloadIdx=${noPayloadIdx} hasDecimalPayloadCmp=${hasDecimalPayloadCmp}`);
    }
  }
}

// C03-02: Whole-repo zero dangling `computed_expr` across all src/**/*.mbt and src/**/pkg.generated.mbti
{
  if (allMbtFiles.length === 0 || allMbtiFiles.length === 0) {
    addResult('C03-02', 'REQ-07.1', 'unknown', 'missing .mbt or .mbti population under src/');
  } else {
    const hits = [];
    for (const full of [...allMbtFiles, ...allMbtiFiles]) {
      const content = fs.readFileSync(full, 'utf8');
      if (content.includes('computed_expr')) {
        hits.push(path.relative(root, full).replace(/\\/g, '/'));
      }
    }
    if (hits.length === 0) {
      addResult('C03-02', 'REQ-07.1', 'pass', 'zero occurrences of dangling computed_expr across all .mbt and .mbti files');
    } else {
      addResult('C03-02', 'REQ-07.1', 'fail', `found computed_expr in ${hits.length} files: ${hits.slice(0, 6).join(', ')}`);
    }
  }
}

// C03-03: Regression tests for no payload predicate index + DecimalValue payload compare
evalAll('C03-03', 'REQ-07.1', allTestSource, [
  'condition_predicate_no_redundant_table_index',
  'payload_condition_decimal_comparison',
]);

// C03-04: Chained ExternalProcess & ScheduledTrigger both invoke bounded Phase 1 propagation (max_chain_depth) in controller
{
  if (epMbt === null || trigMbt === null || controllerMbt === null) {
    addResult('C03-04', 'REQ-07.2', 'unknown', 'external_process.mbt, scheduled_trigger.mbt, or controller.mbt missing');
  } else {
    const okCtrl =
      controllerMbt.includes('max_chain_depth') &&
      controllerMbt.includes('after_propagation_before_finalize');
    const okEp = epMbt.includes('max_chain_depth') || epMbt.includes('propagate_mutations_with_phase1_in_tx');
    const okTrig = trigMbt.includes('max_chain_depth') || trigMbt.includes('propagate_mutations_with_phase1_in_tx');
    if (okCtrl && okEp && okTrig) {
      addResult('C03-04', 'REQ-07.2', 'pass', 'controller, external_process, and scheduled_trigger all wire bounded-depth Phase 1 chaining');
    } else {
      addResult('C03-04', 'REQ-07.2', 'fail', `okCtrl=${okCtrl} okEp=${okEp} okTrig=${okTrig}`);
    }
  }
}

// C03-05: Dual-DB tests for ExternalProcess A -> B chaining & max_chain_depth cycle protection
evalAll('C03-05', 'REQ-07.2', allTestSource, [
  'chained_external_process_in_same_tx',
  'chained_external_process_depth_guard',
]);

// C03-06: Unified DistanceMetric type alias to @core.VectorMetric (no duplicate enum)
{
  if (storageMbti === null || storageTypesMbt === null) {
    addResult('C03-06', 'REQ-07.3', 'unknown', 'storage .mbti or types.mbt missing');
  } else {
    const hasAlias = storageMbti.includes('pub type DistanceMetric = @core.VectorMetric') ||
      storageTypesMbt.includes('pub type DistanceMetric = @core.VectorMetric');
    const noDupEnum = !storageTypesMbt.includes('pub(all) enum DistanceMetric');
    if (hasAlias && noDupEnum) {
      addResult('C03-06', 'REQ-07.3', 'pass', '@storage.DistanceMetric aliases @core.VectorMetric with zero duplicate enum');
    } else {
      addResult('C03-06', 'REQ-07.3', 'fail', `hasAlias=${hasAlias} noDupEnum=${noDupEnum}`);
    }
  }
}

// C03-07: Top-level ManagedRuntime / new_managed_controller + Property::bytes + ScopedSequenceInitializer::new
{
  if (rootMbti === null || coreMbti === null || facadeMbt === null) {
    addResult('C03-07', 'REQ-07.3', 'unknown', 'root .mbti, core .mbti, or facade.mbt missing');
  } else {
    const combined = rootMbti + '\n' + coreMbti + '\n' + facadeMbt;
    evalAll('C03-07', 'REQ-07.3', combined, [
      'pub struct ManagedRuntime',
      'new_managed_controller',
      'pub fn Property::bytes(',
      'pub fn ScopedSequenceInitializer::new(',
    ]);
  }
}

// C03-08: README.mbt.md demonstrates ManagedRuntime / new_managed_controller
evalAll('C03-08', 'REQ-07.3', readmeMbt, [
  'new_managed_controller',
]);

// C03-09: src/perceus_stress_test.mbt covers ManagedRuntime AND chained ExternalProcess
evalAll('C03-09', 'REQ-07.3', perceusMbt, [
  'new_managed_controller',
  'settle_external_process',
]);

// Authoritative internal-jargon regex for comments and test titles (preserves N-1, SHA-256, UTF-16, IEEE-754):
const jargonRe = /\b(Q-?0[1-9]|Q-?[1-9][0-9]|BUG-[A-Z]\d+(?:-\d+)?|DEF-(?:[A-Z]\d+(?:-\d+)?|\d+)|REQ-\d+|C0\d-\d+|C-\d{2}|D-(?:C\d+-)?\d{2}|R-\d{2}|N-\d{2}|O-\d{2}|WB-\d{2}|M-0[1-9]|M\d{2}-WB-\d{2}|B-\d{2}|Cycle\s+\d+)\b/g;

function scanJargon(fileList) {
  let hitCount = 0;
  const hitFiles = [];
  const samples = [];
  for (const full of fileList) {
    const rel = path.relative(root, full).replace(/\\/g, '/');
    const lines = fs.readFileSync(full, 'utf8').split('\n');
    let fileHits = 0;
    for (let i = 0; i < lines.length; i++) {
      const line = lines[i];
      const trimmed = line.trim();
      let targetText = '';
      if (/^(?:async\s+)?test\s+"/.test(trimmed)) {
        const m = trimmed.match(/^(?:async\s+)?test\s+"([^"]*)"/);
        if (m) targetText += m[1];
      }
      const cIdx = line.indexOf('//');
      if (cIdx >= 0) targetText += ' ' + line.slice(cIdx);
      if (!targetText) continue;
      const ms = [...targetText.matchAll(jargonRe)].map((m) => m[0]);
      if (ms.length > 0) {
        fileHits += ms.length;
        if (samples.length < 8) samples.push(`${rel}:${i + 1}[${ms.join(',')}]`);
      }
    }
    if (fileHits > 0) {
      hitCount += fileHits;
      hitFiles.push(rel);
    }
  }
  return { hitCount, hitFiles, samples };
}

// C03-10: Whole-repo non-test src/**/*.mbt zero internal jargon in comments
{
  const nonTestFiles = allMbtFiles.filter((f) => !f.endsWith('_test.mbt') && !f.endsWith('_wbtest.mbt'));
  if (nonTestFiles.length === 0) {
    addResult('C03-10', 'REQ-07.4', 'unknown', 'no non-test .mbt files found under src/');
  } else {
    const { hitCount, hitFiles, samples } = scanJargon(nonTestFiles);
    if (hitCount === 0) {
      addResult('C03-10', 'REQ-07.4', 'pass', `0 internal jargon hits across all ${nonTestFiles.length} non-test .mbt files`);
    } else {
      addResult(
        'C03-10',
        'REQ-07.4',
        'fail',
        `${hitCount} jargon hits across ${hitFiles.length}/${nonTestFiles.length} non-test files (e.g. ${samples.join(', ')})`,
      );
    }
  }
}

// C03-11: Whole-repo test src/**/*_(wb)?test.mbt zero internal jargon in comments & test titles
{
  if (allTestFiles.length === 0) {
    addResult('C03-11', 'REQ-07.4', 'unknown', 'no test .mbt files found under src/');
  } else {
    const { hitCount, hitFiles, samples } = scanJargon(allTestFiles);
    if (hitCount === 0) {
      addResult('C03-11', 'REQ-07.4', 'pass', `0 internal jargon hits across all ${allTestFiles.length} test .mbt files`);
    } else {
      addResult(
        'C03-11',
        'REQ-07.4',
        'fail',
        `${hitCount} jargon hits across ${hitFiles.length}/${allTestFiles.length} test files (e.g. ${samples.join(', ')})`,
      );
    }
  }
}

const pass = results.filter((r) => r.status === 'pass').length;
const fail = results.filter((r) => r.status === 'fail').length;
const unknown = results.filter((r) => r.status === 'unknown').length;

if (jsonMode) {
  console.log(JSON.stringify({ contract: 'C-03', total: results.length, pass, fail, unknown, results }, null, 2));
} else {
  console.log(`C-03 (REQ-07) | total=${results.length} pass=${pass} fail=${fail} unknown=${unknown}`);
  for (const r of results) {
    console.log(`  [${r.status.toUpperCase()}] ${r.id} (${r.req}): ${r.detail}`);
  }
}
process.exit(fail === 0 && unknown === 0 ? 0 : 1);
