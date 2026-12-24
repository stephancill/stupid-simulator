#!/usr/bin/env python3
"""Locks the resident pages of the files this machine has in use, so a memory snapshot keeps them.
Lambda MicroVMs come back with most of the page cache gone, and re-reading it from the cold disk takes minutes.
usage: lockcache.py LIMIT_MB DONE_FILE [DIR...]: files mapped by any process first, then resident files under DIRs."""
import ctypes, os, signal, stat, sys
libc = ctypes.CDLL(None, use_errno=True)
libc.mmap.restype = ctypes.c_void_p
libc.mmap.argtypes = [ctypes.c_void_p, ctypes.c_size_t, ctypes.c_int, ctypes.c_int, ctypes.c_int, ctypes.c_long]
for f in (libc.mincore, libc.mlock, libc.munmap): f.argtypes = [ctypes.c_void_p, ctypes.c_size_t] + ([ctypes.c_void_p] if f is libc.mincore else [])
P, GAP = 4096, 16
limit, done, dirs = int(sys.argv[1]) << 20, sys.argv[2], sys.argv[3:]
seen, locked, areas, skipped = set(), 0, 0, 0
def lock(path):
    global locked, areas, skipped
    try:
        fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW if not path.startswith("/proc/") else os.O_RDONLY)
    except OSError: return
    try:
        st = os.fstat(fd)
        if not stat.S_ISREG(st.st_mode) or not st.st_size or (st.st_dev, st.st_ino) in seen: return
        seen.add((st.st_dev, st.st_ino))
        n = (st.st_size + P - 1) // P
        a = libc.mmap(None, n * P, 1, 1, fd, 0)
        if a in (None, ctypes.c_void_p(-1).value): return
        v = (ctypes.c_ubyte * n)()
        if libc.mincore(a, n * P, v): libc.munmap(a, n * P); return
        b = bytes(x & 1 for x in v) if n < 1 << 16 else bytes(v).translate(bytes(i & 1 for i in range(256)))
        i, kept = b.find(1), False
        while i >= 0:
            j = i
            while True:  # to the end of this run, bridging small gaps
                e = b.find(0, j); e = n if e < 0 else e
                k = b.find(1, e)
                if k < 0 or k - e > GAP: break
                j = k
            size = (e - i) * P
            if locked + size > limit or areas > 60000: skipped += size
            elif libc.mlock(a + i * P, size) == 0: locked += size; areas += 1; kept = True
            else: skipped += size
            i = k
        if not kept: libc.munmap(a, n * P)
    finally: os.close(fd)
for pid in filter(str.isdigit, os.listdir("/proc")):
    if int(pid) == os.getpid(): continue
    try: names = os.listdir(f"/proc/{pid}/map_files")
    except OSError: names = []
    for name in names: lock(f"/proc/{pid}/map_files/{name}")
    lock(f"/proc/{pid}/exe")
mapped = locked
for top in dirs:
    dev = os.stat(top).st_dev
    for root, ds, files in os.walk(top):
        ds[:] = [d for d in ds if os.path.isdir(os.path.join(root, d)) and os.lstat(os.path.join(root, d)).st_dev == dev]
        for f in files: lock(os.path.join(root, f))
print(f"locked {locked >> 20} MB in {areas} areas ({mapped >> 20} MB of it mapped by processes), skipped {skipped >> 20} MB, {len(seen)} files", flush=True)
open(done, "w").close()
while True: signal.pause()
