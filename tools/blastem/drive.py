import subprocess, sys, time, os
out, dur = sys.argv[1], float(sys.argv[2])
def x(*a): subprocess.run(['xdotool'] + list(a), env=os.environ, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
t0 = time.time(); n = 0; fire = False; nextshot = 2.0; started = False
while True:
    t = time.time() - t0
    if t > dur: break
    if not started and t > 8: x('keydown', 'Return'); time.sleep(0.15); x('keyup', 'Return'); started = True
    if started:
        want = int((t * 60) % 8) < 4
        if want != fire: x('keydown' if want else 'keyup', 'a'); fire = want
    if t >= nextshot:
        subprocess.run(['import', '-window', 'root', os.path.join(out, 'shot_%04d.png' % int(t))], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        nextshot += 5.0
    time.sleep(0.01)
