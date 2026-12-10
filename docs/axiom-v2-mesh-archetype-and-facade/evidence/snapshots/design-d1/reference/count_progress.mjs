#!/usr/bin/env node
// Aggregates total remaining Q-06 contract gaps (`fail + unknown`) across C-01, C-02, C-03.
import cp from 'node:child_process';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const root = process.argv[2] ? path.resolve(process.argv[2]) : process.cwd();

const scripts = [
  ['C-01', path.join(__dirname, 'check_facade_and_activity.mjs')],
  ['C-02', path.join(__dirname, 'check_schema_error_coverage.mjs')],
  ['C-03', path.join(__dirname, 'check_mesh_archetype_contracts.mjs')],
];

let totalGaps = 0;
let totalMembers = 0;
let totalPass = 0;
let totalUnknown = 0;

for (const [label, script] of scripts) {
  const res = cp.spawnSync('node', [script, root], { encoding: 'utf8' });
  const m = res.stdout.match(/Total members:\s*(\d+).*?pass:\s*(\d+)\s*\|\s*fail:\s*(\d+)\s*\|\s*unknown:\s*(\d+)/);
  if (!m) {
    console.error(`[ERROR] Could not parse output of ${label}:\n${res.stdout}\n${res.stderr}`);
    process.exit(2);
  }
  const members = Number(m[1]);
  const pass = Number(m[2]);
  const fail = Number(m[3]);
  const unk = Number(m[4]);
  totalMembers += members;
  totalPass += pass;
  totalUnknown += unk;
  totalGaps += fail + unk;
  console.log(`${label}: total=${members} pass=${pass} fail=${fail} unknown=${unk} exit=${res.status}`);
}

console.log(`SUMMARY: total_members=${totalMembers} pass=${totalPass} unknown=${totalUnknown} q06_contract_gaps=${totalGaps}`);
process.exit(totalGaps === 0 ? 0 : 1);
