#!/usr/bin/env node
// Executable Perceus multi-window RSS & peak-memory-footprint oracle (`D-05`, `C-03`).
// Builds the native test binary with `moon test --build-only`, then directly invokes
// `./_build/native/debug/test/axiom.blackbox_test.exe perceus_stress_test.mbt:0-1`
// under `/usr/bin/time -l` (measuring the actual test process, NOT the `moon` CLI wrapper).

import cp from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';

const args = process.argv.slice(2);
let root = process.cwd();
let lowIters = 200;
let highIters = 600;
let markerPrefix = 'AXIOM_V2_PERCEUS';
let customBinary = null;
let testSelector = 'perceus_stress_test.mbt:0-1';

for (let i = 0; i < args.length; i++) {
  if (args[i] === '--root' && args[i + 1]) root = path.resolve(args[++i]);
  else if (args[i] === '--low' && args[i + 1]) lowIters = Number(args[++i]);
  else if (args[i] === '--high' && args[i + 1]) highIters = Number(args[++i]);
  else if (args[i] === '--marker' && args[i + 1]) markerPrefix = args[++i];
  else if (args[i] === '--binary' && args[i + 1]) customBinary = path.resolve(args[++i]);
  else if (args[i] === '--selector' && args[i + 1]) testSelector = args[++i];
}

const envPath = `${process.env.HOME}/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:${process.env.PATH || ''}`;
const baseEnv = { ...process.env, PATH: envPath };

let binaryPath = customBinary;
if (!binaryPath) {
  const build = cp.spawnSync(
    'moon',
    ['test', '--build-only', '--target', 'native', 'src/perceus_stress_test.mbt'],
    { cwd: root, env: baseEnv, encoding: 'utf8' },
  );
  if (build.status !== 0) {
    console.error(`[FAIL] moon test --build-only exited ${build.status}`);
    console.error(build.stdout);
    console.error(build.stderr);
    process.exit(1);
  }
  binaryPath = path.join(root, '_build', 'native', 'debug', 'test', 'axiom.blackbox_test.exe');
}

if (!fs.existsSync(binaryPath)) {
  console.error(`[FAIL] native test binary not found: ${binaryPath}`);
  process.exit(1);
}

function measureWindow(iters) {
  const runArgs = customBinary ? [String(iters)] : [testSelector];
  const res = cp.spawnSync(
    '/usr/bin/time',
    ['-l', binaryPath, ...runArgs],
    {
      cwd: root,
      env: { ...baseEnv, AXIOM_PERCEUS_ITERS: String(iters) },
      encoding: 'utf8',
    },
  );
  const combined = `${res.stdout}\n${res.stderr}`;
  if (res.status !== 0) {
    return {
      ok: false,
      iters,
      reason: `process exited with non-zero status ${res.status}`,
      raw: combined.slice(0, 800),
    };
  }
  const markerRe = new RegExp(`${markerPrefix}:iters=(\\d+),dispatches=(\\d+)`);
  const markerMatch = combined.match(markerRe);
  if (!markerMatch) {
    return {
      ok: false,
      iters,
      reason: `missing required marker ${markerPrefix}:iters=<N>,dispatches=<D>`,
      raw: combined.slice(0, 800),
    };
  }
  const observedIters = Number(markerMatch[1]);
  const observedDispatches = Number(markerMatch[2]);
  if (observedIters !== iters || observedDispatches < iters * 2) {
    return {
      ok: false,
      iters,
      reason: `marker mismatch: observed iters=${observedIters} (expected ${iters}), dispatches=${observedDispatches}`,
      raw: combined.slice(0, 800),
    };
  }
  const rssMatch = combined.match(/(\d+)\s+maximum resident set size/);
  const peakMatch = combined.match(/(\d+)\s+peak memory footprint/);
  const realMatch = combined.match(/([0-9.]+)\s+real\b/);
  if (!rssMatch || !peakMatch) {
    return {
      ok: false,
      iters,
      reason: `failed to parse /usr/bin/time -l RSS or peak memory footprint`,
      raw: combined.slice(0, 800),
    };
  }
  return {
    ok: true,
    iters: observedIters,
    dispatches: observedDispatches,
    rssBytes: Number(rssMatch[1]),
    peakBytes: Number(peakMatch[1]),
    realSec: realMatch ? Number(realMatch[1]) : 0,
  };
}

const low = measureWindow(lowIters);
if (!low.ok) {
  console.error(`[FAIL] low window (${lowIters} iters): ${low.reason}\n${low.raw}`);
  process.exit(1);
}
const high = measureWindow(highIters);
if (!high.ok) {
  console.error(`[FAIL] high window (${highIters} iters): ${high.reason}\n${high.raw}`);
  process.exit(1);
}

const rssLimit = Math.floor(low.rssBytes * 1.15) + 4 * 1024 * 1024;
const peakLimit = Math.floor(low.peakBytes * 1.15) + 2 * 1024 * 1024;
const rssPass = high.rssBytes <= rssLimit;
const peakPass = high.peakBytes <= peakLimit;
const rssDelta = high.rssBytes - low.rssBytes;
const peakDelta = high.peakBytes - low.peakBytes;

console.log(`C-03 Direct Native Perceus RSS Oracle (${binaryPath})`);
console.log(`Low  window (iters=${low.iters}, dispatches=${low.dispatches}): real=${low.realSec}s, rss=${low.rssBytes} B, peak=${low.peakBytes} B`);
console.log(`High window (iters=${high.iters}, dispatches=${high.dispatches}): real=${high.realSec}s, rss=${high.rssBytes} B, peak=${high.peakBytes} B`);
console.log(`RSS  check: delta=${rssDelta} B, limit=${rssLimit} B -> ${rssPass ? 'PASS' : 'FAIL'}`);
console.log(`Peak check: delta=${peakDelta} B, limit=${peakLimit} B -> ${peakPass ? 'PASS' : 'FAIL'}`);

process.exit(rssPass && peakPass ? 0 : 1);
