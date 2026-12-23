#!/bin/bash
# run.sh <test file without .mbt>: both targets; prints the lines of the probe and whether native says the same
cd "$(dirname "$0")/${CLONE:-probe}"
for t in js native; do NODE_PATH=$PWD/node_modules timeout 600 moon test --target $t src/$1.mbt > ../$1-$t.txt 2>&1; echo "rc $1 $t $?"; grep -A2 -E '^(SQLite|Postgre)|^Total|failed|Error' ../$1-$t.txt | grep -v '^--' | sort -u > ../$1-$t.lines; done
cat ../$1-js.lines; diff ../$1-js.lines ../$1-native.lines && echo "== native the same"
