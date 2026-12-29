#!/usr/bin/python3 -I
"""Control channel for the Mac app. Listens on vsock only and answers only the host (CID 2)."""
import base64, json, os, socket, subprocess, threading

PORT = 7000
ENV = {'DISPLAY': ':0', 'XAUTHORITY': '/run/wxcage-x/auth', 'PATH': '/usr/bin:/bin:/usr/sbin:/sbin', 'LANG': 'C.UTF-8'}
LOCK = threading.Lock()
NOSHARE = '/run/wxcage/noshare'

def run(*a, timeout=15):
    return subprocess.run(a, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, env=ENV, timeout=timeout, check=True).stdout

def share(on):
    """Mac clipboard sharing. Off during automation, so neither side can paste what the other just copied."""
    if on:
        if os.path.exists(NOSHARE):
            os.remove(NOSHARE)
        return
    if not os.path.exists(NOSHARE):
        open(NOSHARE, 'w').close()
    subprocess.run(['pkill', '-x', 'spice-vdagent'])

def status(q):
    if isinstance(q.get('share'), bool):
        share(q['share'])
    try:
        with open('/run/wxcage/install.json') as f:
            st = json.load(f)
    except (OSError, ValueError):
        st = {'phase': 'starting', 'percent': 0, 'detail': ''}
    st['running'] = subprocess.run(['pgrep', '-x', 'wechat'], stdout=subprocess.DEVNULL).returncode == 0
    st['clipboard_shared'] = subprocess.run(['pgrep', '-x', 'spice-vdagent'], stdout=subprocess.DEVNULL).returncode == 0
    try:
        st['screen'] = [int(n) for n in run('xdotool', 'getdisplaygeometry', timeout=3).split()]
    except (subprocess.SubprocessError, ValueError):
        st['screen'] = None
    try:
        st['version'] = os.readlink('/data/app/current')
    except OSError:
        st['version'] = None
    return st

def screenshot(_):
    return {'png': base64.b64encode(run('maim', '--hidecursor', '-m', '3')).decode()}

def clipboard(q):
    text = str(q['text'])
    if len(text) > 20000:
        raise ValueError('text too long')
    share(False)
    subprocess.run(['xclip', '-selection', 'clipboard', '-in'], input=text.encode(), stdout=subprocess.DEVNULL,
                   stderr=subprocess.DEVNULL, env=ENV, timeout=5, check=True)
    return {}

def restart(_):
    subprocess.run(['pkill', '-x', 'wechat'])
    return {}

def update(_):
    subprocess.Popen(['/usr/lib/wxcage/get-wechat', '--update'])
    return {}

def poweroff(_):
    subprocess.Popen(['systemctl', 'poweroff'])
    return {}

OPS = {f.__name__: f for f in (status, screenshot, clipboard, restart, update, poweroff)}

def serve(c):
    with c:
        c.settimeout(30)
        try:
            q = json.loads(c.makefile('rb').readline(262144))
            op = q.get('op')
            if op not in OPS:
                raise ValueError('unknown op')
            if op == 'status':
                r = status(q)
            else:
                with LOCK:
                    r = OPS[op](q)
            r = {'ok': True, **r}
        except Exception as e:
            r = {'ok': False, 'error': f'{type(e).__name__}: {e}'}
        try:
            c.sendall(json.dumps(r).encode() + b'\n')
        except OSError:
            pass

s = socket.socket(socket.AF_VSOCK, socket.SOCK_STREAM)
s.bind((socket.VMADDR_CID_ANY, PORT))
s.listen(16)
while True:
    c, (cid, _) = s.accept()
    if cid != socket.VMADDR_CID_HOST:
        c.close()
        continue
    threading.Thread(target=serve, args=(c,), daemon=True).start()
