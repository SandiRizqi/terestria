"""Caster tiruan yang meniru InaCORS (Leica GNSS Spider) untuk engine_gga_test.

Seperti mountpoint InaCORS (nmea=1): balas `ICY 200 OK`, lalu DIAM sampai rover
mengirim GGA. Setelah GGA diterima: kirim RTCM 1005 tiap detik. Koneksi ketiga
dst. menolak (401) untuk menguji pesan error.
"""
import base64, socket, sys, threading, time

def crc24q(b):
    c = 0
    for x in b:
        c ^= x << 16
        for _ in range(8):
            c <<= 1
            if c & 0x1000000: c ^= 0x1864CFB
    return c & 0xFFFFFF

def msg1005(x, y, z):
    v = 0; n = 0
    def put(val, bits):
        nonlocal v, n
        v = (v << bits) | (val & ((1 << bits) - 1)); n += bits
    put(1005, 12); put(1, 12); put(0, 6); put(1, 1); put(0, 1); put(1, 1); put(0, 1)
    put(round(x * 1e4), 38); put(0, 1); put(0, 1); put(round(y * 1e4), 38); put(0, 2)
    put(round(z * 1e4), 38)
    assert n == 152
    p = v.to_bytes(19, 'big')
    f = b'\xd3' + len(p).to_bytes(2, 'big') + p
    return f + crc24q(f).to_bytes(3, 'big')

FRAME = msg1005(-2476899.0, 5857560.0, -280000.0)
AUTH = base64.b64encode(b'rover:pa#ss').decode()

def client(s):
    req = b''
    while b'\r\n\r\n' not in req:
        d = s.recv(1024)
        if not d: return
        req += d
    t = req.decode('latin1')
    if f'Basic {AUTH}' not in t:
        print('AUTH BAD', flush=True)
        s.sendall(b'HTTP/1.0 401 Unauthorized\r\n\r\n'); s.close(); return
    print('AUTH OK', t.split(' ')[1], flush=True)
    s.sendall(b'ICY 200 OK\r\n\r\n')
    buf = b''
    while b'GGA' not in buf or b'\r\n' not in buf[buf.find(b'GGA'):]:
        d = s.recv(1024)
        if not d: print('CLOSED WITHOUT GGA', flush=True); return
        buf += d
    print('GGA', buf[buf.find(b'$'):].decode('latin1').strip(), flush=True)
    try:
        while True: s.sendall(FRAME); time.sleep(0.5)
    except OSError: pass

srv = socket.socket(); srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
srv.bind(('127.0.0.1', int(sys.argv[1]))); srv.listen(5)
while True:
    c, _ = srv.accept(); threading.Thread(target=client, args=(c,), daemon=True).start()
