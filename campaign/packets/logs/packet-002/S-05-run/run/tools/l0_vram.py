# Built-in VRAM sampler: Level Zero sysman (zesMemoryGetState), same call
# path this fork uses in ggml/src/ggml-sycl/mem.cpp (state.free / state.size).
# Prints one line:  OK used=<bytes> total=<bytes>
# plus MOD audit lines (review these once on the Arc host - vram-modules
# audit). Modules outside (1 GiB, L0_MAX_MOD] are skipped so the 30 GiB host
# module does not contaminate the 16+24 GiB cards. Override entirely with
# VRAM_CMD in the harness (e.g. previous-campaign sysman_sampler).
import ctypes as C
import os
import sys

MAX_MOD = int(os.environ.get("L0_MAX_MOD", str(28 << 30)))
MIN_MOD = 1 << 30

def load(names):
    for n in names:
        try:
            return C.CDLL(n)
        except OSError:
            continue
    return None

ze = load(["libze_loader.so.1", "libze_loader.so"])
if ze is None:
    print("ERR libze_loader not found - set VRAM_CMD to an external sampler")
    sys.exit(2)
sysm = load(["libze_sysman.so.1", "libze_sysman.so"]) or ze
if ze.zeInit(C.c_int(1)) != 0:              # ZE_INIT_FLAG_GPU_ONLY
    print("ERR zeInit(GPU_ONLY) failed")
    sys.exit(2)
if sysm.zesInit(C.c_uint(0)) != 0:
    print("ERR zesInit failed")
    sys.exit(2)

class MemState(C.Structure):
    # zes_mem_state_t: stype, pNext, health, free, size, (+ trailing
    # fields we do not read; padded so the library can fill them)
    _fields_ = [("stype", C.c_uint),
                ("pNext", C.c_void_p),
                ("health", C.c_uint),
                ("free", C.c_uint64),
                ("size", C.c_uint64),
                ("pad", C.c_uint64 * 12)]

used = total = 0
nd = C.c_uint(0)
if ze.zeDriverGet(C.byref(nd), None) != 0 or nd.value == 0:
    print("ERR zeDriverGet")
    sys.exit(2)
drv = (C.c_void_p * nd.value)()
if ze.zeDriverGet(C.byref(nd), drv) != 0:
    print("ERR zeDriverGet(fill)")
    sys.exit(2)
best_stype = [None]

def get_state(mod):
    cands = [6, 0, 1, 2, 3, 4, 5, 7, 8, 9, 10, 11, 12]
    if best_stype[0] is not None:
        cands = [best_stype[0]] + [c for c in cands if c != best_stype[0]]
    for stype in cands:
        st = MemState()
        st.stype = stype
        if sysm.zesMemoryGetState(mod, C.byref(st)) == 0:
            best_stype[0] = stype
            return st
    return None

nmod_seen = 0
for i in range(nd.value):
    nv = C.c_uint(0)
    if ze.zeDeviceGet(drv[i], C.byref(nv), None) != 0 or nv.value == 0:
        continue
    devs = (C.c_void_p * nv.value)()
    if ze.zeDeviceGet(drv[i], C.byref(nv), devs) != 0:
        continue
    for j in range(nv.value):
        nm = C.c_uint(0)
        r = sysm.zesDeviceEnumMemoryModules(devs[j], C.byref(nm), None)
        if r != 0 or nm.value == 0:
            continue
        mods = (C.c_void_p * nm.value)()
        if sysm.zesDeviceEnumMemoryModules(devs[j], C.byref(nm),
                                           mods) != 0:
            continue
        for k in range(nm.value):
            st = get_state(mods[k])
            if st is None:
                print("ERR zesMemoryGetState (no stype worked) "
                      "- set VRAM_CMD")
                sys.exit(2)
            if st.size == 0:
                continue
            keep = MIN_MOD < st.size <= MAX_MOD
            print("MOD drv=%d dev=%d mod=%d size=%d free=%d keep=%d"
                  % (i, j, k, st.size, st.free, 1 if keep else 0))
            nmod_seen += 1
            if keep:
                used += st.size - st.free
                total += st.size
if total == 0 or nmod_seen == 0:
    print("ERR no usable memory modules (adjust L0_MAX_MOD or VRAM_CMD)")
    sys.exit(2)
print("OK used=%d total=%d" % (used, total))
