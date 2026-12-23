#!/bin/bash
# usage: exits.sh <repo>. Every place of a dispatch that can fail, and what holds events next to the array of the attempt.
cd "$1/src/runtime" || exit 1
echo "# who calls the body of an attempt, and the one place that registers"
grep -nE 'execute_dispatch_attempt_in_tx_inner\(|execute_dispatch_attempt_in_tx\(|with_attempt_events\(' *.mbt | grep -v _test
for f in execute_dispatch_attempt_in_tx_inner run_phase1_hooks_and_propagate_once; do
  echo "# $f: lines that raise or hand an error on"
  awk -v f="Controller::$f" '/^\/\/\/\|/{on=0} index($0,"fn ") && index($0,f"("){on=1} on && /raise |catch \{|_in_tx\(|handler\(|propagate_with_async_hooks\(|on_audit|run_phase1/ {printf "%d: %s\n",NR,$0}' controller.mbt
  echo "# $f: arrays of events of its own"
  awk -v f="Controller::$f" '/^\/\/\/\|/{on=0} index($0,"fn ") && index($0,f"("){on=1} on && /: Array\[@storage.RecordMutationEvent\] =|defer |errdefer / {printf "%d: %s\n",NR,$0}' controller.mbt
done
echo "# dispatch_event_source_with_post_commit_depth: the same, inside the function given to with_attempt_events"
awk '/^\/\/\/\|/{on=0} /fn / && /Controller::dispatch_event_source_with_post_commit_depth\(/{on=1} on && /with_attempt_events\(/{in_=1} on && in_ && /on_rollback=/{in_=0} on && in_ && /raise |catch \{|_in_tx\(|handler\(|propagate_with_async_hooks\(|run_phase1|: Array\[@storage.RecordMutationEvent\] =|defer / {printf "%d: %s\n",NR,$0}' controller.mbt
echo "# Scheduler::propagate_with_async_hooks: arrays of events and what is done with them when it fails"
awk '/^\/\/\/\|/{on=0} /fn Scheduler::propagate_with_async_hooks\(/{on=1} on && /: Array\[@storage.RecordMutationEvent\] =|errdefer|take_recorded_events/ {printf "%d: %s\n",NR,$0}' scheduler.mbt
