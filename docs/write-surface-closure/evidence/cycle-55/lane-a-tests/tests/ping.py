"""usage: ping.py <out> <seconds>
Every 100 ms one TCP connect to a listener of this process on 127.0.0.1, and one to the container on 127.0.0.1:55439.
Prints each connect that took more than 200 ms, or failed; at the end the numbers."""
import socket, sys, threading, time
out = open(sys.argv[1], 'a', buffering=1); end = time.time() + float(sys.argv[2])
srv = socket.socket(); srv.bind(('127.0.0.1', 0)); srv.listen(128)
def accept():
    while True:
        c, _ = srv.accept(); c.close()
threading.Thread(target=accept, daemon=True).start()
count = {}
def one(name, port):
    while time.time() < end:
        t = time.time(); s = socket.socket(); s.settimeout(100)
        try:
            s.connect(('127.0.0.1', port)); r = 'ok'
        except OSError as e: r = repr(e)
        lp = s.getsockname()[1] if r == 'ok' else 0
        d = time.time() - t; s.close()
        k = (name, r if r != 'ok' else ('slow' if d > .2 else 'ok')); count[k] = count.get(k, 0) + 1
        if d > .2 or r != 'ok':
            print(time.strftime('%H:%M:%S', time.localtime(t)), name, r, '%.2f s' % d, 'from port', lp, file=out)
        time.sleep(.1)
ts = [threading.Thread(target=one, args=a) for a in (('own', srv.getsockname()[1]), ('container', 55439)) for _ in range(3)]
[t.start() for t in ts]; [t.join() for t in ts]
print('totals', count, file=out)
