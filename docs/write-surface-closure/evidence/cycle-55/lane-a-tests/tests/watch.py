"""usage: watch.py <out> <seconds>
Once a second: how many states pf has (zprint, needs no root), and how long one TCP connect to a listener of this
process on 127.0.0.1 takes. The container has no part in it."""
import re, socket, subprocess, sys, threading, time
out = open(sys.argv[1], 'a', buffering=1); end = time.time() + float(sys.argv[2])
srv = socket.socket(); srv.bind(('127.0.0.1', 0)); srv.listen(128)
def accept():
    while True:
        c, _ = srv.accept(); c.close()
threading.Thread(target=accept, daemon=True).start()
def states():
    t = subprocess.run(['zprint', 'pfstatepl'], capture_output=True, text=True).stdout
    return int(re.search(r'^pfstatepl +\d+ +\S+ +\S+ +\S+ +\d+ +(\d+)', t, re.M).group(1))
def connect():
    t = time.time(); s = socket.socket(); s.settimeout(100)
    try: s.connect(srv.getsockname()); r = ''
    except OSError as e: r = ' ' + str(e)
    s.close(); d = time.time() - t
    if d > .2 or r: print(time.strftime('%H:%M:%S', time.localtime(t)), 'connect took %.2f s%s' % (d, r), file=out)
while time.time() < end:
    print(time.strftime('%H:%M:%S'), 'pf states', states(), file=out)
    threading.Thread(target=connect, daemon=True).start(); time.sleep(1)
time.sleep(12)
