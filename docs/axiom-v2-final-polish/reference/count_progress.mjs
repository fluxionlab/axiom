#!/usr/bin/env node
// Aggregates C-01, C-02, and C-03 executable oracles into the single progress metric
// `polish_contract_gaps(down)` = sum(fail + unknown across C-01, C-02, C-03).

import cp from 'node:child_process';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const args = process.argv.slice(2);
let root = process.cwd();
for (let i = 0; i < args.length; i++) {
  if (args[i] === '--root' && args[i + 1]) root = path.resolve(args[++i]);
}

const scripts = [
  'check_c01_perf_routing_locks.mjs',
  'check_c02_ownership_encapsulation_migration.mjs',
  'check_c03_ergonomics_chaining_hygiene.mjs',
];

let totalMembers = 0;
let totalPass = 0;
let totalFail = 0;
let totalUnknown = 0;

for (const sc of scripts) {
  const full = path.join(__dirname, sc);
  const res = cp.spawnSync('node', [full, '--root', root, '--json'], { encoding: 'utf8' });
  let parsed;
  try {
    parsed = JSON.parse(res.stdout);
  } catch (e) {
    console.error(`[UNKNOWN] failed to parse JSON from ${sc}: ${res.stdout} ${res.stderr}`);
    process.exit(2);
  }
  totalMembers += parsed.total;
  totalPass += parsed.pass;
  totalFail += parsed.fail;
  totalUnknown += parsed.unknown;
  console.log(`${parsed.contract}: total=${parsed.total} pass=${parsed.pass} fail=${parsed.fail} unknown=${parsed.unknown}`);
}

const gaps = totalFail + totalUnknown;
console.log(`SUMMARY: total_members=${totalMembers} pass=${totalPass} fail=${totalFail} unknown=${totalUnknown} polish_contract_gaps=${gaps}`);
process.exit(gaps === 0 ? 0 : 1);
