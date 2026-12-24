"""usage: per-connection.py <connections>
How many pf states one closed TCP connection on 127.0.0.1 leaves, and for how long. Own listener: PostgreSQL has no part.
Other programs move the count too: run it when the machine is quiet."""
import re, socket, subprocess, sys, threading, time
n = int(sys.argv[1]); srv = socket.socket(); srv.bind(('127.0.0.1', 0)); srv.listen(128)
def accept():
    while True:
        c, _ = srv.accept(); c.recv(1); c.close()
threading.Thread(target=accept, daemon=True).start()
def states():
    t = subprocess.run(['zprint', 'pfstatepl'], capture_output=True, text=True).stdout
    return int(re.search(r'^pfstatepl +\d+ +\S+ +\S+ +\S+ +\d+ +(\d+)', t, re.M).group(1))
before = [states()]
for _ in range(5): time.sleep(1); before.append(states())
print('before', before)
t0 = time.time()
for _ in range(n): c = socket.create_connection(srv.getsockname()); c.close()
print('%d connections opened and closed in %.2f s' % (n, time.time() - t0))
while time.time() - t0 < 120:
    print('%5.1f s  %d' % (time.time() - t0, states())); time.sleep(5)
