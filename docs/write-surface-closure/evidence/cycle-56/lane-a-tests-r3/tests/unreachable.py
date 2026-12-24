#!/usr/bin/env python3
"""Whether verify.py takes a database that cannot be reached for the failure it expects. Every transaction
of the tests of the read is refused a connection when it begins, as in `hidden.sh.txt` of the acceptor.
Expected of each line: `does not count, run again` twice, then `NOT AS EXPECTED`; exit 1.

usage: unreachable.py <repository> <commit> <directory to make>     (under the lock of the variants; SQLite only)
"""
import os, sys
here = os.path.dirname(os.path.abspath(__file__))
path = os.path.join(here, '../../../cycle-55/lane-a-tests-r2/tests/verify.py')
sys.argv = [path] + sys.argv[1:] + ['sqlite']
source = open(path).read()
at = source.index('def change(')
extra = r'''
variants['unreachable'] = [(READ, '  let tx : ReadGateTx = {\n', '  if self.gate.fail {\n    raise @driver.DriverError::ConnectionFailed("connect ETIMEDOUT 127.0.0.1:55439")\n  }\n  let tx : ReadGateTx = {\n'),
    (READ, '  let _ = ctrl.dispatch("Put", @runtime.InteractionContext::new())\n  ctrl\n', '  let _ = ctrl.dispatch("Put", @runtime.InteractionContext::new())\n  gate.fail = true\n  ctrl\n')]
plan = [('SQLite', 'unreachable', READ, block, 1, [block], both) for block in reads('SQLite')]

'''
exec(compile(source[:at] + extra + source[at:], path, 'exec'))
