#!/usr/bin/env python3
"""
ArekOS (Vitrum KDE) — Generador de QR ISO/IEC 18004 (Byte, EC-M) y listener mDNS
para emparejamiento ADB inalámbrico (Android 11+: WIFI:T:ADB;S:<svc>;P:<pwd>;;).
Cero dependencias externas.
"""
import os
import secrets
import shutil
import subprocess
import sys
import time

# ── Reed-Solomon GF(256), poly 0x11d ─────────────────────────────────────────
GF_EXP = [0] * 512
GF_LOG = [0] * 256
_x = 1
for _i in range(255):
    GF_EXP[_i] = _x
    GF_LOG[_x] = _i
    _x <<= 1
    if _x & 0x100:
        _x ^= 0x11D
for _i in range(255, 512):
    GF_EXP[_i] = GF_EXP[_i - 255]


def gf_mul(a: int, b: int) -> int:
    return 0 if a == 0 or b == 0 else GF_EXP[GF_LOG[a] + GF_LOG[b]]


def rs_poly(deg: int) -> list[int]:
    p = [1]
    for i in range(deg):
        nxt = [0] * (len(p) + 1)
        for j, c in enumerate(p):
            nxt[j] ^= c
            nxt[j + 1] ^= gf_mul(c, GF_EXP[i])
        p = nxt
    return p


def rs_encode(data: list[int], ec_len: int) -> list[int]:
    gen = rs_poly(ec_len)
    buf = data + [0] * ec_len
    for i in range(len(data)):
        coef = buf[i]
        if coef != 0:
            for j in range(1, len(gen)):
                buf[i + j] ^= gf_mul(gen[j], coef)
    return buf[len(data):]


# Version specs for EC Level M: (version, size, total_data_cw, blocks, data_per_block, ec_per_block, align_centers)
SPECS_M = [
    (3, 29, 44, 1, 44, 26, [6, 22]),
    (4, 33, 64, 2, 32, 18, [6, 26]),
    (5, 37, 86, 2, 43, 24, [6, 30]),
]


def make_qr_matrix(text: str) -> list[list[int]]:
    raw = text.encode("utf-8")
    spec = None
    for s in SPECS_M:
        # 4 bits mode + 8 bits len + 8*len(raw) + 4 bits term <= total_data_cw * 8
        if len(raw) + 2 <= s[2]:
            spec = s
            break
    if spec is None:
        raise ValueError("Payload demasiado largo para QR v3-v5")

    ver, size, total_dcw, nblocks, dpb, ecpb, aligns = spec

    # Bitstream: Byte mode (0100) + 8-bit length + payload
    bits: list[int] = [0, 1, 0, 0]
    for b in [len(raw)] + list(raw):
        for sh in range(7, -1, -1):
            bits.append((b >> sh) & 1)
    # Terminator & byte alignment
    for _ in range(min(4, total_dcw * 8 - len(bits))):
        bits.append(0)
    while len(bits) % 8:
        bits.append(0)
    codewords = [
        sum(bits[i + k] << (7 - k) for k in range(8))
        for i in range(0, len(bits), 8)
    ]
    pad = [0xEC, 0x11]
    while len(codewords) < total_dcw:
        codewords.append(pad[len(codewords) % 2])

    # Split blocks + RS EC + interleave
    data_blocks = [codewords[i * dpb:(i + 1) * dpb] for i in range(nblocks)]
    ec_blocks = [rs_encode(b, ecpb) for b in data_blocks]
    interleaved: list[int] = []
    for i in range(dpb):
        for b in data_blocks:
            interleaved.append(b[i])
    for i in range(ecpb):
        for b in ec_blocks:
            interleaved.append(b[i])

    # Build matrix (-1 = unassigned)
    mat = [[-1] * size for _ in range(size)]
    func = [[False] * size for _ in range(size)]

    def put(r: int, c: int, v: int) -> None:
        if 0 <= r < size and 0 <= c < size:
            mat[r][c] = v
            func[r][c] = True

    # Finder patterns + separators
    for fr, fc in ((0, 0), (0, size - 7), (size - 7, 0)):
        for r in range(-1, 8):
            for c in range(-1, 8):
                if 0 <= r <= 6 and 0 <= c <= 6:
                    v = 1 if (r in (0, 6) or c in (0, 6) or (2 <= r <= 4 and 2 <= c <= 4)) else 0
                else:
                    v = 0
                put(fr + r, fc + c, v)

    # Alignment patterns
    for ar in aligns:
        for ac in aligns:
            if func[ar][ac]:
                continue
            for r in range(-2, 3):
                for c in range(-2, 3):
                    put(ar + r, ac + c, 1 if max(abs(r), abs(c)) in (0, 2) else 0)

    # Timing patterns
    for i in range(8, size - 8):
        put(6, i, 1 - (i % 2))
        put(i, 6, 1 - (i % 2))

    # Dark module & reserve format info areas
    put(size - 8, 8, 1)
    for i in range(9):
        if not func[8][i]:
            put(8, i, 0)
        if not func[i][8]:
            put(i, 8, 0)
    for i in range(8):
        if not func[8][size - 1 - i]:
            put(8, size - 1 - i, 0)
        if not func[size - 1 - i][8]:
            put(size - 1 - i, 8, 0)

    # Place data bits
    bit_iter = ((cw >> sh) & 1 for cw in interleaved for sh in range(7, -1, -1))
    col = size - 1
    up = True
    while col > 0:
        if col == 6:
            col -= 1
        rows = range(size - 1, -1, -1) if up else range(size)
        for r in rows:
            for c in (col, col - 1):
                if not func[r][c]:
                    mat[r][c] = next(bit_iter, 0)
        up = not up
        col -= 2

    # Mask 0: (r + c) % 2 == 0
    for r in range(size):
        for c in range(size):
            if not func[r][c] and (r + c) % 2 == 0:
                mat[r][c] ^= 1

    # Format info: EC Level M (00) + Mask 0 (000) -> 5-bit data = 00000
    # BCH(15,5) of 00000 is 0, XOR with mask 101010000010010 = 0x5412
    fmt = 0x5412
    fmt_bits = [(fmt >> i) & 1 for i in range(14, -1, -1)]
    c1 = [(8, 0), (8, 1), (8, 2), (8, 3), (8, 4), (8, 5), (8, 7), (8, 8),
          (7, 8), (5, 8), (4, 8), (3, 8), (2, 8), (1, 8), (0, 8)]
    c2 = [(size - 1, 8), (size - 2, 8), (size - 3, 8), (size - 4, 8), (size - 5, 8), (size - 6, 8), (size - 7, 8),
          (8, size - 8), (8, size - 7), (8, size - 6), (8, size - 5), (8, size - 4), (8, size - 3), (8, size - 2), (8, size - 1)]
    for b, (r, c) in zip(fmt_bits, c1):
        mat[r][c] = b
    for b, (r, c) in zip(fmt_bits, c2):
        mat[r][c] = b

    return mat


def write_svg(mat: list[list[int]], out_path: str) -> None:
    size = len(mat)
    quiet = 3
    total = size + quiet * 2
    parts = [
        f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {total} {total}" shape-rendering="crispEdges">',
        f'<rect width="{total}" height="{total}" fill="#FFFFFF"/>',
    ]
    for r, row in enumerate(mat):
        for c, val in enumerate(row):
            if val:
                parts.append(f'<rect x="{c + quiet}" y="{r + quiet}" width="1" height="1" fill="#111318"/>')
    parts.append("</svg>")
    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    with open(out_path, "w", encoding="utf-8") as f:
        f.write("".join(parts))


def find_adb() -> str:
    local = os.path.expanduser("~/.local/share/vitrum/scrcpy/adb")
    return shutil.which("adb") or (local if os.access(local, os.X_OK) else "")


def cmd_generar() -> int:
    svc = "vitrum-" + secrets.token_hex(3)
    pwd = secrets.token_hex(4)
    payload = f"WIFI:T:ADB;S:{svc};P:{pwd};;"
    out = os.path.expanduser("~/.cache/vitrum-telefono-qr.svg")
    write_svg(make_qr_matrix(payload), out)
    print(f"svg={out}")
    print(f"service={svc}")
    print(f"password={pwd}")
    return 0


def cmd_esperar(svc: str, pwd: str, timeout_s: int = 90) -> int:
    adb = find_adb()
    if not adb:
        print("ERROR: adb no encontrado", file=sys.stderr)
        return 1
    deadline = time.time() + timeout_s
    while time.time() < deadline:
        try:
            out = subprocess.check_output([adb, "mdns", "services"], text=True, timeout=3, stderr=subprocess.DEVNULL)
        except Exception:
            out = ""
        for line in out.splitlines():
            if "_adb-tls-pairing._tcp" in line:
                parts = line.split()
                if len(parts) >= 3 and (svc in parts[0] or parts[0].startswith("studio-") or parts[0].startswith("vitrum-")):
                    addr = parts[-1]
                    res = subprocess.run([adb, "pair", addr, pwd], capture_output=True, text=True, timeout=10)
                    combined = (res.stdout + " " + res.stderr).strip()
                    if "Successfully paired" in combined:
                        ip = addr.split(":")[0]
                        subprocess.run(["kwriteconfig6", "--file", "vitrumrc", "--group", "Telefono", "--key", "WifiIp", ip], stderr=subprocess.DEVNULL)
                        subprocess.run(["kwriteconfig6", "--file", "vitrumrc", "--group", "Telefono", "--key", "Vinculado", "true"], stderr=subprocess.DEVNULL)
                        # Esperar brevemente a que anuncie _adb-tls-connect._tcp y conectar
                        time.sleep(1.2)
                        try:
                            out2 = subprocess.check_output([adb, "mdns", "services"], text=True, timeout=3, stderr=subprocess.DEVNULL)
                            for l2 in out2.splitlines():
                                if "_adb-tls-connect._tcp" in l2 and ip in l2:
                                    subprocess.run([adb, "connect", l2.split()[-1]], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=4)
                                    break
                        except Exception:
                            pass
                        print(f"PAIRED|{ip}")
                        return 0
        time.sleep(0.8)
    print("TIMEOUT")
    return 2


if __name__ == "__main__":
    if len(sys.argv) < 2:
        print("Uso: vitrum-telefono-qr.py [generar|esperar <svc> <pwd> [seg]]", file=sys.stderr)
        sys.exit(1)
    if sys.argv[1] == "generar":
        sys.exit(cmd_generar())
    elif sys.argv[1] == "esperar" and len(sys.argv) >= 4:
        t = int(sys.argv[4]) if len(sys.argv) >= 5 else 90
        sys.exit(cmd_esperar(sys.argv[2], sys.argv[3], t))
    sys.exit(1)
