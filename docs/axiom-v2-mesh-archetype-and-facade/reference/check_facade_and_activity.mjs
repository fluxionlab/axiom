#!/usr/bin/env node
// Structural oracle for Core Goal 1 (`C-01`):
// Derives population from all 7 active subpackages' `pkg.generated.mbti`,
// checks zero `src/activity/` residue across active code/docs, and verifies
// 100% top-level public symbol re-export in `src/facade.mbt` + `src/pkg.generated.mbti`.
// Unrecognized `pub` declaration lines are explicitly classified as `unknown` (fail).

import fs from 'node:fs';
import path from 'node:path';
import { performance } from 'node:perf_hooks';

const root = process.argv[2] ? path.resolve(process.argv[2]) : process.cwd();
const activeSubpkgs = [
  'core',
  'driver',
  'storage',
  'runtime',
  'computations',
  'async_computations',
  'migration',
];

const facadePath = path.join(root, 'src', 'facade.mbt');
const rootMbtiPath = path.join(root, 'src', 'pkg.generated.mbti');
const rootMoonPkgPath = path.join(root, 'src', 'moon.pkg');
const readmePath = path.join(root, 'README.mbt.md');

const facadeText = fs.readFileSync(facadePath, 'utf8');
const rootMbtiText = fs.readFileSync(rootMbtiPath, 'utf8');
const rootMoonPkgText = fs.readFileSync(rootMoonPkgPath, 'utf8');
const readmeText = fs.readFileSync(readmePath, 'utf8');

// Known intentional disambiguation aliases in root facade
const facadeAliases = new Map([
  ['runtime::type:NodeId', ['ComputationNodeId', 'NodeId']],
]);

const results = [];
const sampleTimingsMs = [];

function record(kind, id, status, detail) {
  results.push({ kind, id, status, detail });
}

// 1. Check `src/activity/` directory retirement and active code/doc references
{
  const t0 = performance.now();
  const actDir = path.join(root, 'src', 'activity');
  if (fs.existsSync(actDir)) {
    record('activity_retirement', 'dir:src/activity', 'fail', 'src/activity directory still exists');
  } else {
    record('activity_retirement', 'dir:src/activity', 'pass', 'src/activity directory removed');
  }
  sampleTimingsMs.push(performance.now() - t0);

  const t1 = performance.now();
  if (/fluxionlab\/axiom\/activity/.test(rootMoonPkgText)) {
    record('activity_retirement', 'import:src/moon.pkg', 'fail', 'src/moon.pkg still imports fluxionlab/axiom/activity');
  } else {
    record('activity_retirement', 'import:src/moon.pkg', 'pass', 'src/moon.pkg clean');
  }
  sampleTimingsMs.push(performance.now() - t1);

  const t2 = performance.now();
  if (/@activity\b|ActivityManager|ActivityNodeId|activity_entity_name/.test(facadeText + '\n' + rootMbtiText)) {
    record('activity_retirement', 'facade:src/facade.mbt', 'fail', 'src/facade.mbt or src/pkg.generated.mbti still references @activity');
  } else {
    record('activity_retirement', 'facade:src/facade.mbt', 'pass', 'facade clean of @activity');
  }
  sampleTimingsMs.push(performance.now() - t2);

  const t3 = performance.now();
  if (/src\/activity\/|ActivityManager|ActivityGroup|ActivityNodeId|activity_entity_name/.test(readmeText)) {
    record('activity_retirement', 'doc:README.mbt.md', 'fail', 'README.mbt.md still references retired Activity subsystem');
  } else {
    record('activity_retirement', 'doc:README.mbt.md', 'pass', 'README.mbt.md clean of Activity');
  }
  sampleTimingsMs.push(performance.now() - t3);

  // Scan all active `.mbt` and `moon.pkg` files under `src/` (excluding `src/activity/`)
  const t4 = performance.now();
  const activeSourceRefs = [];
  function walkSrc(dir) {
    for (const ent of fs.readdirSync(dir, { withFileTypes: true })) {
      const full = path.join(dir, ent.name);
      const rel = path.relative(root, full);
      if (rel === 'src/activity' || rel.startsWith('src/activity/')) continue;
      if (ent.isDirectory()) {
        walkSrc(full);
      } else if (ent.name.endsWith('.mbt') || ent.name === 'moon.pkg') {
        const content = fs.readFileSync(full, 'utf8');
        if (/@activity\b|fluxionlab\/axiom\/activity|\bActivityManager\b|\bActivityCall\b|\bActivityGroup\b|\bActivityNodeId\b|\bActivityStateError\b|\bactivity_entity_name\b/.test(content)) {
          activeSourceRefs.push(rel);
        }
      }
    }
  }
  walkSrc(path.join(root, 'src'));
  if (activeSourceRefs.length > 0) {
    record('activity_retirement', 'scan:src/**', 'fail', `active files still reference Activity: ${activeSourceRefs.join(', ')}`);
  } else {
    record('activity_retirement', 'scan:src/**', 'pass', '0 active source/test references to Activity');
  }
  sampleTimingsMs.push(performance.now() - t4);
}

// 2. Structural parse of all 7 active subpackage `pkg.generated.mbti` files
for (const pkg of activeSubpkgs) {
  const mbtiPath = path.join(root, 'src', pkg, 'pkg.generated.mbti');
  if (!fs.existsSync(mbtiPath)) {
    record('subpkg_mbti', `mbti:${pkg}`, 'unknown', `missing ${mbtiPath}`);
    continue;
  }
  const lines = fs.readFileSync(mbtiPath, 'utf8').split('\n');
  for (let i = 0; i < lines.length; i++) {
    const line = lines[i];
    if (!line.startsWith('pub')) continue;
    const tStart = performance.now();

    // Trait impls and type methods (`Type::method`, including generic `fn[T] Type::method`) are carried automatically with the type/trait
    if (/^pub impl\b/.test(line)) continue;
    if (/^pub (?:async )?fn(?:\[[^\]]+\])? [A-Za-z0-9_]+::/.test(line)) continue;

    let symKind = null;
    let symName = null;
    let m;
    if ((m = line.match(/^pub(?:\(all\))?\s+(?:struct|enum|suberror|type)\s+([A-Za-z0-9_]+)/))) {
      symKind = 'type';
      symName = m[1];
    } else if ((m = line.match(/^pub(?:\(open\))?\s+trait\s+([A-Za-z0-9_]+)/))) {
      symKind = 'trait';
      symName = m[1];
    } else if ((m = line.match(/^pub\s+(?:async\s+)?(?:fn(?:\[[^\]]+\])?|let)\s+([A-Za-z0-9_]+)(?:\s|\(|\[)/))) {
      symKind = 'val';
      symName = m[1];
    } else {
      // Unknown pub line — explicit unknown branch (never silently pass)
      record('facade_symbol', `${pkg}:line:${i + 1}`, 'unknown', `unrecognized pub declaration: ${line}`);
      sampleTimingsMs.push(performance.now() - tStart);
      continue;
    }

    const key = `${pkg}::${symKind}:${symName}`;
    const acceptedNames = facadeAliases.get(key) ?? [symName];
    const inFacade = acceptedNames.some((n) => new RegExp(`\\b${n}\\b`).test(facadeText));
    const inRootMbti = acceptedNames.some((n) => new RegExp(`\\b${n}\\b`).test(rootMbtiText));
    if (inFacade && inRootMbti) {
      record('facade_symbol', key, 'pass', 're-exported in src/facade.mbt and src/pkg.generated.mbti');
    } else if (inFacade && !inRootMbti) {
      record('facade_symbol', key, 'fail', 'present in src/facade.mbt but missing in src/pkg.generated.mbti (run moon info)');
    } else {
      record('facade_symbol', key, 'fail', `missing top-level re-export in src/facade.mbt`);
    }
    sampleTimingsMs.push(performance.now() - tStart);
  }
}

const passCount = results.filter((r) => r.status === 'pass').length;
const failItems = results.filter((r) => r.status === 'fail');
const unknownItems = results.filter((r) => r.status === 'unknown');
const sortedTimings = [...sampleTimingsMs].sort((a, b) => a - b);
const medianMs = sortedTimings.length > 0 ? sortedTimings[Math.floor(sortedTimings.length / 2)] : 0;

console.log(`C-01 Structural Facade & Activity Oracle (${root})`);
console.log(`Total members: ${results.length} | pass: ${passCount} | fail: ${failItems.length} | unknown: ${unknownItems.length}`);
console.log(`Median per-member check cost: ${medianMs.toFixed(4)} ms (samples=${sampleTimingsMs.length})`);

if (failItems.length > 0) {
  console.log('\n--- FAIL ITEMS ---');
  for (const item of failItems) {
    console.log(`[FAIL] ${item.kind} ${item.id}: ${item.detail}`);
  }
}
if (unknownItems.length > 0) {
  console.log('\n--- UNKNOWN ITEMS ---');
  for (const item of unknownItems) {
    console.log(`[UNKNOWN] ${item.kind} ${item.id}: ${item.detail}`);
  }
}

process.exit(failItems.length === 0 && unknownItems.length === 0 ? 0 : 1);
